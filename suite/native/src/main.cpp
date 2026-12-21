// BeamNG Performance Suite native add-on (BNGPerfSuite.addon64), loaded by ReShade.
//
// What it does:
//   - checks the GPU and driver and tells the F3 menu which features this PC can run
//   - runs NVIDIA Reflex (low latency, boost, frame limiter) on the game's D3D12 device,
//     unless Zip's DLSS 5 mod (Streamline) already runs Reflex
//   - measures shown FPS, PC latency and GPU use for the overlay
//   - reports whether Reflex2Warp (Frame Warp) and Zip's frame generation are present
//
// It talks to the game mod through two JSON files in <BeamNG user folder>/settings/perfsuite/.
// Fail-safe rules: it only acts inside BeamNG.drive, only on D3D12, only on NVIDIA, and every
// driver call checks its result. If anything is missing it reports why and does nothing else.

#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shlobj.h>
#include <d3d12.h>
#include <dxgi1_4.h>

#include <nvapi.h>
#include <reshade.hpp>

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <cwchar>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "json_lite.hpp"

extern "C" __declspec(dllexport) const char *NAME = "BeamNG Performance Suite";
extern "C" __declspec(dllexport) const char *DESCRIPTION = "Reflex, live stats and feature checks for the Performance Suite F3 menu in BeamNG.drive.";

using namespace reshade::api;

namespace {

constexpr const char *kVersion = "0.4.0";

// ---------------------------------------------------------------- small helpers

HMODULE g_self = nullptr;

void log_line(reshade::log::level lvl, const std::string &msg) {
	reshade::log::message(lvl, ("[PerfSuite] " + msg).c_str());
}

std::string narrow(const std::wstring &w) {
	if (w.empty()) return {};
	int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), int(w.size()), nullptr, 0, nullptr, nullptr);
	std::string s(size_t(n), '\0');
	WideCharToMultiByte(CP_UTF8, 0, w.c_str(), int(w.size()), s.data(), n, nullptr, nullptr);
	return s;
}

std::wstring module_path(HMODULE m) {
	wchar_t p[MAX_PATH] = {};
	GetModuleFileNameW(m, p, MAX_PATH);
	return p;
}

std::wstring folder_of(const std::wstring &path) {
	size_t i = path.find_last_of(L"\\/");
	return i == std::wstring::npos ? std::wstring() : path.substr(0, i + 1);
}

bool file_exists(const std::wstring &p) {
	DWORD a = GetFileAttributesW(p.c_str());
	return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY);
}

uint64_t write_time(const std::wstring &p) {
	WIN32_FILE_ATTRIBUTE_DATA d;
	if (!GetFileAttributesExW(p.c_str(), GetFileExInfoStandard, &d)) return 0;
	return (uint64_t(d.ftLastWriteTime.dwHighDateTime) << 32) | d.ftLastWriteTime.dwLowDateTime;
}

bool read_file(const std::wstring &p, std::string &out, size_t max_bytes) {
	HANDLE f = CreateFileW(p.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr);
	if (f == INVALID_HANDLE_VALUE) return false;
	LARGE_INTEGER size;
	bool ok = GetFileSizeEx(f, &size) && size.QuadPart > 0 && uint64_t(size.QuadPart) <= max_bytes;
	if (ok) {
		out.resize(size_t(size.QuadPart));
		DWORD got = 0;
		ok = ReadFile(f, out.data(), DWORD(out.size()), &got, nullptr) && got == out.size();
	}
	CloseHandle(f);
	return ok;
}

bool write_file_atomic(const std::wstring &p, const std::string &text) {
	const std::wstring tmp = p + L".tmp";
	HANDLE f = CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
	if (f == INVALID_HANDLE_VALUE) return false;
	DWORD written = 0;
	bool ok = WriteFile(f, text.data(), DWORD(text.size()), &written, nullptr) && written == text.size();
	CloseHandle(f);
	if (ok) ok = MoveFileExW(tmp.c_str(), p.c_str(), MOVEFILE_REPLACE_EXISTING) != FALSE;
	if (!ok) DeleteFileW(tmp.c_str());
	return ok;
}

std::wstring known_folder(REFKNOWNFOLDERID id) {
	PWSTR p = nullptr;
	std::wstring r;
	if (SUCCEEDED(SHGetKnownFolderPath(id, 0, nullptr, &p)) && p) r = p;
	CoTaskMemFree(p);
	if (!r.empty() && r.back() != L'\\') r += L'\\';
	return r;
}

double qpc_ms() {
	static LARGE_INTEGER freq = [] { LARGE_INTEGER f; QueryPerformanceFrequency(&f); return f; }();
	LARGE_INTEGER t;
	QueryPerformanceCounter(&t);
	return double(t.QuadPart) * 1000.0 / double(freq.QuadPart);
}

// ---------------------------------------------------------------- state

struct Request {
	std::string reflex_mode = "off"; // off, on, boost
	int fps_limit = 0;
	bool gpu_usage = true;
	double seq = -1;
	// Frame Warp (BeamNG Frame Warp), sent on when fw_seq changes
	double fw_seq = -1;
	bool fw_enabled = true;
	double fw_strength = 0, fw_edge_blur = 1.5, fw_clean = 2;
	bool fw_with_fg = true;
	bool fw_mouse = false;           // raw mouse turns (off: followed through the game's camera)
};

struct GpuInfo {
	std::string name;
	unsigned vendor = 0, device_id = 0;
	std::string driver;
	unsigned driver_number = 0; // e.g. 61664 for 616.64
	std::string arch;
	int series = 0;              // 20, 30, 40, 50, or 0 if unknown / older
};

std::mutex g_mx;
Request g_req;
GpuInfo g_gpu;
std::wstring g_user_folder;                 // ...\settings\perfsuite\ inside the BeamNG user folder
std::atomic<bool> g_run{false};
std::thread g_worker;
int g_device_count = 0;                     // the worker runs while any device exists
std::atomic<bool> g_nvml_ready{false};

std::atomic<bool> g_in_beamng{false};
std::atomic<bool> g_is_d3d12{false};
std::atomic<bool> g_nvapi_ok{false};
ID3D12Device *g_d3d = nullptr;             // AddRef'd while we hold it
device *g_device = nullptr;

// Things other mods bring, checked every couple of seconds (they can load late).
std::atomic<bool> g_streamline{false};      // sl.interposer.dll: Zip's DLSS 5 mod
std::atomic<bool> g_dlss_g{false};          // sl.dlss_g.dll: its frame generation
std::atomic<bool> g_reflex2warp{false};     // reflex2warp.addon64: Frame Warp (upstream)
std::atomic<bool> g_bngfw{false};           // BNGFrameWarp.addon64: our Frame Warp
std::wstring g_bngfw_folder;
std::atomic<bool> g_dlss_loaded{false};     // nvngx_dlss.dll: the game's DLSS is running
std::atomic<bool> g_dlss_nr_loaded{false};  // nvngx_dlssnr.dll: DLSS 5 neural rendering is running
std::wstring g_r2w_ini;

// Reflex, touched only on the present thread after setup.
std::atomic<bool> g_reflex_dirty{true};
std::atomic<bool> g_reflex_running{false};
uint64_t g_frame_id = 1;

// Stats.
std::atomic<uint64_t> g_present_count{0};
std::atomic<uint32_t> g_out_w{0}, g_out_h{0};
std::atomic<double> g_presented_fps{0};
std::atomic<double> g_latency_ms{-1};
std::atomic<double> g_ai_frame_ms{0};
std::atomic<double> g_gpu_usage{-1};

// Zip's frame generation, from the "FG status" lines its runtime writes to BeamNG.NativeDLSS.log
// (about once a minute: presents, generated frames and the requested multiplier, counted since start).
struct ZipFg {
	bool seen = false;        // a status line from this game process
	int requested = 0;        // what Zip asked Streamline for (0 off, 2..6)
	double generated = 0, presents = 0;
	double prev_generated = -1, prev_presents = -1;
	int working = -1;         // 1 generating, 0 asked for but no generated frames, -1 not known yet
	std::wstring log;
};
ZipFg g_zipfg;

// ---------------------------------------------------------------- user folder

// Finds <user folder>\settings\perfsuite\ by looking for the request file the game mod writes.
// BNGPerfSuite.ini next to the add-on can name the user folder directly ([Paths] UserFolder=).
std::wstring find_perfsuite_folder() {
	wchar_t buf[MAX_PATH] = {};
	const std::wstring ini = folder_of(module_path(g_self)) + L"BNGPerfSuite.ini";
	GetPrivateProfileStringW(L"Paths", L"UserFolder", L"", buf, MAX_PATH, ini.c_str());
	if (buf[0]) {
		std::wstring u = buf;
		if (u.back() != L'\\' && u.back() != L'/') u += L'\\';
		return u + L"settings\\perfsuite\\";
	}
	const std::wstring local = known_folder(FOLDERID_LocalAppData);
	const std::wstring docs = known_folder(FOLDERID_Documents);
	const std::wstring bases[] = { local + L"BeamNG\\BeamNG.drive\\", local + L"BeamNG.drive\\", docs + L"BeamNG.drive\\" };
	std::wstring best;
	uint64_t best_time = 0;
	for (const auto &base : bases) {
		WIN32_FIND_DATAW fd;
		HANDLE h = FindFirstFileW((base + L"*").c_str(), &fd);
		if (h == INVALID_HANDLE_VALUE) continue;
		do {
			if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) || fd.cFileName[0] == L'.') continue;
			const std::wstring dir = base + fd.cFileName + L"\\settings\\perfsuite\\";
			const uint64_t t = write_time(dir + L"native_request.json");
			if (t > best_time) { best_time = t; best = dir; }
		} while (FindNextFileW(h, &fd));
		FindClose(h);
	}
	return best;
}

// ---------------------------------------------------------------- GPU

void detect_gpu() {
	GpuInfo g;
	if (g_d3d) {
		LUID luid = g_d3d->GetAdapterLuid();
		IDXGIFactory4 *factory = nullptr;
		if (SUCCEEDED(CreateDXGIFactory1(IID_PPV_ARGS(&factory)))) {
			IDXGIAdapter1 *adapter = nullptr;
			if (SUCCEEDED(factory->EnumAdapterByLuid(luid, IID_PPV_ARGS(&adapter)))) {
				DXGI_ADAPTER_DESC1 d = {};
				if (SUCCEEDED(adapter->GetDesc1(&d))) {
					g.name = narrow(d.Description);
					g.vendor = d.VendorId;
					g.device_id = d.DeviceId;
				}
				adapter->Release();
			}
			factory->Release();
		}
	}
	if (g.vendor == 0x10DE && NvAPI_Initialize() == NVAPI_OK) {
		g_nvapi_ok = true;
		NvU32 ver = 0;
		NvAPI_ShortString branch = {};
		if (NvAPI_SYS_GetDriverAndBranchVersion(&ver, branch) == NVAPI_OK) {
			char b[32];
			std::snprintf(b, sizeof(b), "%u.%02u", ver / 100, ver % 100);
			g.driver = b;
			g.driver_number = ver;
		}
		NvPhysicalGpuHandle gpus[NVAPI_MAX_PHYSICAL_GPUS] = {};
		NvU32 count = 0;
		if (NvAPI_EnumPhysicalGPUs(gpus, &count) == NVAPI_OK) {
			NvPhysicalGpuHandle pick = count ? gpus[0] : nullptr;
			for (NvU32 i = 0; i < count; ++i) {
				NvU32 dev = 0, sub = 0, rev = 0, ext = 0;
				if (NvAPI_GPU_GetPCIIdentifiers(gpus[i], &dev, &sub, &rev, &ext) == NVAPI_OK && (dev >> 16) == g.device_id) pick = gpus[i];
			}
			if (pick) {
				NV_GPU_ARCH_INFO arch = {};
				arch.version = NV_GPU_ARCH_INFO_VER;
				if (NvAPI_GPU_GetArchInfo(pick, &arch) == NVAPI_OK) {
					const NvU32 a = arch.architecture;
					if (a >= NV_GPU_ARCHITECTURE_GB200) { g.series = 50; g.arch = "Blackwell"; }
					else if (a >= NV_GPU_ARCHITECTURE_AD100) { g.series = 40; g.arch = "Ada Lovelace"; }
					else if (a >= NV_GPU_ARCHITECTURE_GA100) { g.series = 30; g.arch = "Ampere"; }
					else if (a >= NV_GPU_ARCHITECTURE_TU100) { g.series = 20; g.arch = "Turing"; }
					else { g.series = 0; g.arch = "older than RTX"; }
				}
			}
		}
		// GTX 16 cards are Turing without RTX features.
		if (g.series == 20 && g.name.find("RTX") == std::string::npos) g.series = 0;
	}
	std::lock_guard<std::mutex> lock(g_mx);
	g_gpu = g;
	log_line(reshade::log::level::info, "GPU: " + g.name + " driver " + g.driver + " (" + g.arch + ")");
}

// GPU use through NVML, which ships with every NVIDIA driver.
struct Nvml {
	HMODULE dll = nullptr;
	void *dev = nullptr;
	int (*get_util)(void *, unsigned *) = nullptr; // nvmlDeviceGetUtilizationRates, first field is gpu %
	bool tried = false;

	void init(const std::string &want_name) {
		tried = true;
		dll = LoadLibraryExW(L"nvml.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
		if (!dll) return;
		auto init_fn = reinterpret_cast<int (*)()>(GetProcAddress(dll, "nvmlInit_v2"));
		auto count_fn = reinterpret_cast<int (*)(unsigned *)>(GetProcAddress(dll, "nvmlDeviceGetCount_v2"));
		auto handle_fn = reinterpret_cast<int (*)(unsigned, void **)>(GetProcAddress(dll, "nvmlDeviceGetHandleByIndex_v2"));
		auto name_fn = reinterpret_cast<int (*)(void *, char *, unsigned)>(GetProcAddress(dll, "nvmlDeviceGetName"));
		get_util = reinterpret_cast<int (*)(void *, unsigned *)>(GetProcAddress(dll, "nvmlDeviceGetUtilizationRates"));
		if (!init_fn || !count_fn || !handle_fn || !get_util || init_fn() != 0) { get_util = nullptr; return; }
		unsigned n = 0;
		if (count_fn(&n) != 0) { get_util = nullptr; return; }
		for (unsigned i = 0; i < n; ++i) {
			void *h = nullptr;
			if (handle_fn(i, &h) != 0) continue;
			if (!dev) dev = h;
			char name[96] = {};
			if (name_fn && name_fn(h, name, sizeof(name)) == 0 && !want_name.empty() && want_name.find(name) != std::string::npos) { dev = h; break; }
		}
		if (!dev) get_util = nullptr;
	}

	double usage() {
		if (!get_util) return -1;
		unsigned u[2] = {};
		if (get_util(dev, u) != 0) return -1;
		return double(u[0]);
	}
} g_nvml;

// ---------------------------------------------------------------- other mods

void check_other_mods() {
	g_streamline = GetModuleHandleW(L"sl.interposer.dll") != nullptr;
	g_dlss_g = GetModuleHandleW(L"sl.dlss_g.dll") != nullptr;
	g_dlss_loaded = GetModuleHandleW(L"nvngx_dlss.dll") != nullptr;
	g_dlss_nr_loaded = GetModuleHandleW(L"nvngx_dlssnr.dll") != nullptr;
	HMODULE fw = GetModuleHandleW(L"BNGFrameWarp.addon64");
	HMODULE r2w = GetModuleHandleW(L"reflex2warp.addon64");
	g_bngfw = fw != nullptr;
	g_reflex2warp = r2w != nullptr;
	std::lock_guard<std::mutex> lock(g_mx);
	if (fw) {
		g_bngfw_folder = folder_of(module_path(fw));
		g_r2w_ini = g_bngfw_folder + L"BNGFrameWarp.ini";
	} else if (r2w) {
		g_r2w_ini = folder_of(module_path(r2w)) + L"Reflex2Warp.ini";
	}
}

bool reflex_ours() { return g_is_d3d12 && g_nvapi_ok && g_d3d && !g_streamline; }

// ---------------------------------------------------------------- Reflex (present thread)

void marker(NV_LATENCY_MARKER_TYPE type) {
	NV_LATENCY_MARKER_PARAMS p = {};
	p.version = NV_LATENCY_MARKER_PARAMS_VER;
	p.frameID = g_frame_id;
	p.markerType = type;
	NvAPI_D3D_SetLatencyMarker(g_d3d, &p);
}

void apply_sleep_mode() {
	Request r;
	{ std::lock_guard<std::mutex> lock(g_mx); r = g_req; }
	NV_SET_SLEEP_MODE_PARAMS p = {};
	p.version = NV_SET_SLEEP_MODE_PARAMS_VER;
	p.bLowLatencyMode = r.reflex_mode != "off";
	p.bLowLatencyBoost = r.reflex_mode == "boost";
	p.minimumIntervalUs = r.fps_limit > 0 ? NvU32(1000000.0 / r.fps_limit) : 0;
	p.bUseMarkersToOptimize = false;
	const NvAPI_Status s = NvAPI_D3D_SetSleepMode(g_d3d, &p);
	g_reflex_running = s == NVAPI_OK && (p.bLowLatencyMode || p.minimumIntervalUs > 0);
	char b[160];
	std::snprintf(b, sizeof(b), "Reflex %s, boost %s, limit %d fps (result %d)", p.bLowLatencyMode ? "on" : "off", p.bLowLatencyBoost ? "on" : "off", r.fps_limit, int(s));
	log_line(s == NVAPI_OK ? reshade::log::level::info : reshade::log::level::warning, b);
}

void read_latency() {
	static NV_LATENCY_RESULT_PARAMS r; // large: keep off the stack
	std::memset(&r, 0, sizeof(r));
	r.version = NV_LATENCY_RESULT_PARAMS_VER;
	if (NvAPI_D3D_GetLatency(g_d3d, &r) != NVAPI_OK) return;
	double sum = 0, ai = 0;
	int n = 0, ai_n = 0;
	for (const auto &f : r.frameReport) {
		if (f.simStartTime && f.gpuRenderEndTime > f.simStartTime) {
			sum += double(f.gpuRenderEndTime - f.simStartTime) / 1000.0;
			++n;
		}
		if (f.aiFrameTimeUs) { ai += f.aiFrameTimeUs / 1000.0; ++ai_n; }
	}
	g_latency_ms = n ? sum / n : -1.0;
	g_ai_frame_ms = ai_n ? ai / ai_n : 0.0;
}

void worker_main();

// ---------------------------------------------------------------- Zip's frame generation status

// The newest BeamNG.NativeDLSS.log among the places Zip's runtime may write it.
std::wstring find_zip_log() {
	const std::wstring bin = folder_of(module_path(nullptr));
	std::vector<std::wstring> c = { bin + L"BeamNG.NativeDLSS.log", bin + L"BeamNGNative\\BeamNG.NativeDLSS.log",
		bin + L"..\\BeamNG.NativeDLSS.log" };
	std::wstring user;
	{ std::lock_guard<std::mutex> lock(g_mx); user = g_user_folder; }
	if (!user.empty()) {
		// user = ...\current\settings\perfsuite\ : the log may sit in current\ or settings\beamngNative\.
		const std::wstring settings = folder_of(user.substr(0, user.size() - 1));
		const std::wstring current = folder_of(settings.substr(0, settings.size() - 1));
		c.push_back(current + L"BeamNG.NativeDLSS.log");
		c.push_back(settings + L"beamngNative\\BeamNG.NativeDLSS.log");
	}
	std::wstring best;
	uint64_t best_t = 0;
	for (const auto &p : c) { const uint64_t t = write_time(p); if (t > best_t) { best_t = t; best = p; } }
	return best;
}

// Reads the end of the log and keeps the newest "FG status" line of this process.
void check_zip_fg() {
	if (!g_streamline) return;
	ZipFg z;
	{ std::lock_guard<std::mutex> lock(g_mx); z = g_zipfg; }
	if (z.log.empty() || !file_exists(z.log)) z.log = find_zip_log();
	if (z.log.empty()) { std::lock_guard<std::mutex> lock(g_mx); g_zipfg = z; return; }
	HANDLE f = CreateFileW(z.log.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr);
	if (f == INVALID_HANDLE_VALUE) return;
	LARGE_INTEGER size = {};
	GetFileSizeEx(f, &size);
	const LONGLONG want = 96 * 1024;
	LARGE_INTEGER pos;
	pos.QuadPart = size.QuadPart > want ? size.QuadPart - want : 0;
	SetFilePointerEx(f, pos, nullptr, FILE_BEGIN);
	std::string text(size_t(size.QuadPart - pos.QuadPart), '\0');
	DWORD got = 0;
	const BOOL ok = text.empty() ? FALSE : ReadFile(f, &text[0], DWORD(text.size()), &got, nullptr);
	CloseHandle(f);
	if (!ok) return;
	text.resize(got);
	const std::string pid = "pid=" + std::to_string(GetCurrentProcessId()) + "]";
	const size_t at = text.rfind("FG status");
	size_t line = at == std::string::npos ? std::string::npos : text.rfind('\n', at);
	line = line == std::string::npos ? 0 : line + 1;
	if (at == std::string::npos || text.substr(line, at - line).find(pid) == std::string::npos) {
		std::lock_guard<std::mutex> lock(g_mx); g_zipfg.log = z.log; return;
	}
	const size_t end = text.find('\n', at);
	const std::string l = text.substr(at, end == std::string::npos ? std::string::npos : end - at);
	auto num = [&](const char *key) {
		const size_t k = l.find(key);
		return k == std::string::npos ? -1.0 : std::atof(l.c_str() + k + std::strlen(key));
	};
	const double presents = num("presents="), generated = num("generated="), requested = num("requested=");
	if (presents < 0 || generated < 0 || requested < 0) return;
	if (presents != z.presents || !z.seen) {
		z.prev_presents = z.seen ? z.presents : -1;
		z.prev_generated = z.seen ? z.generated : -1;
	}
	z.seen = true;
	z.presents = presents;
	z.generated = generated;
	z.requested = int(requested);
	if (z.requested <= 0) z.working = -1;
	else if (z.prev_presents >= 0) z.working = generated > z.prev_generated ? 1 : 0;
	else z.working = generated > 0 ? 1 : 0;
	std::lock_guard<std::mutex> lock(g_mx);
	if (g_zipfg.working != z.working && z.working == 0)
		log_line(reshade::log::level::warning, "Zip's frame generation asks for " + std::to_string(z.requested) + "x, but Streamline made no generated frames");
	g_zipfg = z;
}

// ---------------------------------------------------------------- ReShade events

// The game makes short-lived test devices at start-up, and ReShade loads and unloads add-ons
// with them, so the worker follows the number of live devices and is always joined before
// ReShade can unload this DLL.
void start_worker() {
	if (g_device_count++ > 0) return;
	g_run = true;
	g_worker = std::thread(worker_main);
}

void stop_worker() {
	if (g_device_count == 0 || --g_device_count > 0) return;
	g_run = false;
	if (g_worker.joinable()) g_worker.join();
}

void on_init_device(device *dev) {
	if (!g_in_beamng) return;
	start_worker(); // also on D3D11 / Vulkan, so the menu can say why features are off
	if (g_device) return;
	if (dev->get_api() != device_api::d3d12) {
		log_line(reshade::log::level::warning, "Not Direct3D 12: Reflex and the GPU checks stay off. Pick 'Launch (D3D12 renderer)' in the BeamNG launcher.");
		return;
	}
	g_device = dev;
	g_is_d3d12 = true;
	g_d3d = reinterpret_cast<ID3D12Device *>(dev->get_native());
	g_d3d->AddRef();
	detect_gpu();
	std::string name;
	{ std::lock_guard<std::mutex> lock(g_mx); name = g_gpu.name; }
	g_nvml.init(name);
	g_nvml_ready = true;
	g_reflex_dirty = true;
}

void on_destroy_device(device *dev) {
	if (g_in_beamng) stop_worker();
	if (dev != g_device) return;
	if (g_reflex_running) {
		NV_SET_SLEEP_MODE_PARAMS p = {};
		p.version = NV_SET_SLEEP_MODE_PARAMS_VER;
		NvAPI_D3D_SetSleepMode(g_d3d, &p);
		g_reflex_running = false;
	}
	g_is_d3d12 = false;
	g_device = nullptr;
	if (g_d3d) { g_d3d->Release(); g_d3d = nullptr; }
}

void on_init_swapchain(swapchain *sc, bool) {
	if (sc->get_device() != g_device) return;
	const resource_desc d = sc->get_device()->get_resource_desc(sc->get_back_buffer(0));
	g_out_w = d.texture.width;
	g_out_h = d.texture.height;
}

void on_present(command_queue *, swapchain *sc, const rect *, const rect *, uint32_t, const rect *) {
	if (!g_device || sc->get_device() != g_device) return;
	++g_present_count;
	if (g_reflex_running && reflex_ours()) {
		marker(SIMULATION_END);
		marker(RENDERSUBMIT_START);
		marker(RENDERSUBMIT_END);
		marker(PRESENT_START);
	}
}

void on_finish_present(command_queue *, swapchain *sc) {
	if (!g_device || sc->get_device() != g_device) return;
	// Shown FPS from the time between presents.
	static double last = 0, acc = 0;
	static int frames = 0;
	const double now = qpc_ms();
	if (last > 0) { acc += now - last; ++frames; }
	last = now;
	if (acc >= 500) { g_presented_fps = frames * 1000.0 / acc; acc = 0; frames = 0; }

	if (g_nvapi_ok && g_d3d && (g_present_count % 30) == 0) read_latency();
	if (!reflex_ours()) {
		// Another Reflex user (Zip's Streamline) showed up: stop our markers and sleep, leave its mode alone.
		g_reflex_running = false;
		return;
	}
	if (g_reflex_running) marker(PRESENT_END);
	if (g_reflex_dirty) { g_reflex_dirty = false; apply_sleep_mode(); }
	if (g_reflex_running) {
		NvAPI_D3D_Sleep(g_d3d);
		++g_frame_id;
		marker(SIMULATION_START);
	}
}

// ---------------------------------------------------------------- status file

std::string feature(bool ok, const std::string &reason, const std::string &note = {}) {
	if (ok) return note.empty() ? "true" : "{\"supported\":true,\"note\":" + json_lite::quote(note) + "}";
	return "{\"supported\":false,\"reason\":" + json_lite::quote(reason) + "}";
}

std::string build_status() {
	GpuInfo g;
	std::wstring r2w_ini;
	Request req;
	ZipFg zfg;
	{ std::lock_guard<std::mutex> lock(g_mx); g = g_gpu; r2w_ini = g_r2w_ini; req = g_req; zfg = g_zipfg; }
	const bool nvidia = g.vendor == 0x10DE;
	std::string base_reason;
	if (!g_is_d3d12) base_reason = "Needs the Direct3D 12 renderer. Pick Launch (D3D12 renderer) in the BeamNG launcher.";
	else if (!nvidia) base_reason = "Needs an NVIDIA GeForce card.";
	else if (!g_nvapi_ok) base_reason = "Couldn't talk to the NVIDIA driver. Updating the driver usually fixes this.";

	std::string reflex_reason = base_reason;
	if (reflex_reason.empty() && g_streamline) reflex_reason = "Zip's DLSS 5 mod runs Reflex while it's installed, and turns it on with its Frame Generation.";
	const bool reflex_ok = reflex_reason.empty();

	std::string fw_reason = base_reason;
	const bool fw_any = g_bngfw || g_reflex2warp;
	if (fw_reason.empty() && !fw_any) fw_reason = "Needs BeamNG Frame Warp (BNGFrameWarp.addon64 in Bin64), which the installer adds.";
	bool fw_enabled = false, fw_with_fg = true, fw_mouse = false;
	int fw_key = g_bngfw ? 0x75 : 0x77, fw_clean = 1;
	double fw_strength = 0, fw_edge = 1;
	if (fw_any && !r2w_ini.empty()) {
		wchar_t t[64];
		auto get = [&](const wchar_t *key, const wchar_t *def) {
			GetPrivateProfileStringW(L"Reflex2Warp", key, def, t, 64, r2w_ini.c_str());
			return _wtof(t);
		};
		fw_enabled = get(L"Enabled", L"1") != 0;
		fw_key = int(get(L"ToggleKey", g_bngfw ? L"117" : L"119"));
		fw_strength = get(L"LatencyReduction", L"0");
		fw_edge = get(L"EdgeBlur", g_bngfw ? L"1.5" : L"1");
		fw_clean = int(get(L"CleanWarp", g_bngfw ? L"2" : L"1"));
		fw_with_fg = get(L"FrameGenerationSupport", L"1") != 0;
		fw_mouse = get(L"MouseTurns", L"0") != 0;
	}
	std::string fw_key_name = (fw_key >= VK_F1 && fw_key <= VK_F24) ? "F" + std::to_string(fw_key - VK_F1 + 1) : "its toggle key";

	std::string fg_reason = base_reason;
	if (fg_reason.empty()) {
		if (g_dlss_g) fg_reason = "Zip's DLSS 5 mod runs Frame Generation. Set it in Options > Graphics, in the ZipNativeDLSS section.";
		else if (g.series && g.series < 40) fg_reason = "DLSS Frame Generation needs an RTX 40 series or newer card.";
		else fg_reason = "Needs Zip's DLSS 5 mod, which the installer can add for you.";
	}

	std::string s = "{";
	s += "\"frame\":" + std::to_string(g_present_count.load()) + ",";
	s += "\"addonVersion\":\"" + std::string(kVersion) + "\",";
	s += "\"api\":\"" + std::string(g_is_d3d12 ? "d3d12" : "other") + "\",";
	s += "\"gpu\":{\"name\":" + json_lite::quote(g.name) + ",\"driver\":" + json_lite::quote(g.driver)
		+ ",\"arch\":" + json_lite::quote(g.arch) + ",\"series\":" + std::to_string(g.series) + ",\"nvidia\":" + (nvidia ? "true" : "false") + "},";
	s += "\"mods\":{\"zipDlss5\":" + std::string(g_streamline ? "true" : "false") + ",\"zipFrameGeneration\":" + (g_dlss_g ? "true" : "false")
		+ ",\"reflex2warp\":" + (g_reflex2warp ? "true" : "false")
		+ ",\"dlssLoaded\":" + (g_dlss_loaded ? "true" : "false") + ",\"dlss5Loaded\":" + (g_dlss_nr_loaded ? "true" : "false") + "},";
	s += "\"features\":{";
	s += "\"reflex\":" + feature(reflex_ok, reflex_reason) + ",";
	s += "\"fpsLimiter\":" + feature(reflex_ok, reflex_reason) + ",";
	s += "\"frameWarp\":" + feature(fw_reason.empty(), fw_reason,
		g_bngfw ? std::string("Changes apply live. ") + fw_key_name + " also switches it."
		        : std::string("Frame Warp is ") + (fw_enabled ? "on" : "off") + ". Press " + fw_key_name + " to switch it, or set its strength in the ReShade menu.") + ",";
	s += "\"frameGeneration\":" + feature(false, fg_reason) + ",";
	s += "\"presetOverride\":" + feature(false, "Coming in a later version of the suite.");
	s += "},";
	s += "\"frameWarp\":{\"installed\":" + std::string(fw_any ? "true" : "false") + ",\"live\":" + (g_bngfw ? "true" : "false")
		+ ",\"name\":" + json_lite::quote(g_bngfw ? "BeamNG Frame Warp" : (g_reflex2warp ? "Reflex2Warp" : ""))
		+ ",\"enabled\":" + (fw_enabled ? "true" : "false") + ",\"latencyReduction\":" + json_lite::num(fw_strength)
		+ ",\"edgeBlur\":" + json_lite::num(fw_edge) + ",\"cleanWarp\":" + std::to_string(fw_clean)
		+ ",\"withFrameGen\":" + (fw_with_fg ? "true" : "false") + ",\"mouseTurns\":" + (fw_mouse ? "true" : "false") + "},";
	s += "\"zipFrameGen\":{\"logFound\":" + std::string(zfg.log.empty() ? "false" : "true") + ",\"seen\":" + (zfg.seen ? "true" : "false")
		+ ",\"requested\":" + std::to_string(zfg.requested) + ",\"generated\":" + json_lite::num(zfg.generated)
		+ ",\"presents\":" + json_lite::num(zfg.presents) + ",\"working\":" + std::to_string(zfg.working) + "},";
	s += "\"reflexRunning\":" + std::string(g_reflex_running ? "true" : "false") + ",";
	s += "\"stats\":{";
	s += "\"outputWidth\":" + std::to_string(g_out_w.load()) + ",\"outputHeight\":" + std::to_string(g_out_h.load());
	s += ",\"presentedFps\":" + json_lite::num(g_presented_fps.load());
	if (g_latency_ms.load() >= 0) s += ",\"pcLatencyMs\":" + json_lite::num(g_latency_ms.load());
	if (g_ai_frame_ms.load() > 0) s += ",\"frameGenActive\":true,\"aiFrameMs\":" + json_lite::num(g_ai_frame_ms.load());
	if (req.gpu_usage && g_gpu_usage.load() >= 0) s += ",\"gpuUsage\":" + json_lite::num(g_gpu_usage.load());
	s += "}}";
	return s;
}

void read_request(const std::wstring &folder) {
	std::string text;
	if (!read_file(folder + L"native_request.json", text, 64 * 1024)) return;
	json_lite::Value v;
	if (!json_lite::parse(text, v)) return;
	Request r;
	r.seq = v["seq"].as_number(-1);
	const std::string mode = v["reflex"]["mode"].as_string("off");
	r.reflex_mode = (mode == "on" || mode == "boost") ? mode : "off";
	const double lim = v["reflex"]["fpsLimit"].as_number(0);
	r.fps_limit = (lim >= 20 && lim <= 1000) ? int(lim) : 0;
	r.gpu_usage = v["overlay"]["gpuUsage"].as_bool(true);
	const auto &rf = v["reflex"];
	r.fw_seq = rf["frameWarpSeq"].as_number(-1);
	r.fw_enabled = rf["frameWarp"].as_bool(true);
	r.fw_strength = rf["frameWarpStrength"].as_number(0);
	r.fw_edge_blur = rf["frameWarpEdgeBlur"].as_number(1.5);
	r.fw_clean = rf["frameWarpCleanWarp"].as_number(2);
	r.fw_with_fg = rf["frameWarpWithFrameGen"].as_bool(true);
	r.fw_mouse = rf["frameWarpMouseTurns"].as_bool(false);
	std::wstring fw_folder;
	bool send_fw = false;
	{
		std::lock_guard<std::mutex> lock(g_mx);
		if (r.reflex_mode != g_req.reflex_mode || r.fps_limit != g_req.fps_limit) g_reflex_dirty = true;
		static bool first = true;
		send_fw = !first && r.fw_seq != g_req.fw_seq && g_bngfw;
		first = false;
		g_req = r;
		fw_folder = g_bngfw_folder;
	}
	if (send_fw && !fw_folder.empty()) {
		char b[360];
		std::snprintf(b, sizeof(b), "[Control]\r\nEnabled=%d\r\nLatencyReduction=%.3f\r\nEdgeBlur=%.3f\r\nCleanWarp=%d\r\nFrameGenerationSupport=%d\r\nMouseTurns=%d\r\nSeq=%.0f\r\n",
			r.fw_enabled ? 1 : 0, r.fw_strength, r.fw_edge_blur, int(r.fw_clean), r.fw_with_fg ? 1 : 0, r.fw_mouse ? 1 : 0, r.fw_seq);
		if (write_file_atomic(fw_folder + L"BNGFrameWarp.control.ini", b))
			log_line(reshade::log::level::info, "Sent Frame Warp settings from the F3 menu");
	}
}

void worker_main() {
	double next_find = 0, next_mods = 0, next_status = 0, next_gpu = 0, next_zip = 0;
	uint64_t request_time = 0;
	std::wstring folder;
	while (g_run) {
		const double now = qpc_ms();
		if (folder.empty() && now >= next_find) {
			folder = find_perfsuite_folder();
			next_find = now + 5000;
			if (!folder.empty()) {
				CreateDirectoryW(folder.c_str(), nullptr);
				{ std::lock_guard<std::mutex> lock(g_mx); g_user_folder = folder; }
				log_line(reshade::log::level::info, "Talking to the game mod in " + narrow(folder));
			}
		}
		if (now >= next_mods) { check_other_mods(); next_mods = now + 2000; }
		if (now >= next_zip) { check_zip_fg(); next_zip = now + 3000; }
		if (now >= next_gpu) { if (g_nvml_ready) g_gpu_usage = g_nvml.usage(); next_gpu = now + 1000; }
		if (!folder.empty()) {
			const uint64_t t = write_time(folder + L"native_request.json");
			if (t && t != request_time) { request_time = t; read_request(folder); }
			if (now >= next_status) {
				next_status = now + 250;
				write_file_atomic(folder + L"native_status.json", build_status());
			}
		}
		std::this_thread::sleep_for(std::chrono::milliseconds(50));
	}
}

bool is_beamng_process() {
	std::wstring exe = module_path(nullptr);
	for (auto &c : exe) c = wchar_t(towlower(c));
	return exe.find(L"beamng.drive") != std::wstring::npos;
}

} // namespace

BOOL APIENTRY DllMain(HMODULE module, DWORD reason, LPVOID) {
	switch (reason) {
	case DLL_PROCESS_ATTACH:
		g_self = module;
		if (!reshade::register_addon(module)) return FALSE;
		g_in_beamng = is_beamng_process();
		if (!g_in_beamng) {
			log_line(reshade::log::level::info, "Not BeamNG.drive, staying idle.");
			return TRUE;
		}
		reshade::register_event<reshade::addon_event::init_device>(on_init_device);
		reshade::register_event<reshade::addon_event::destroy_device>(on_destroy_device);
		reshade::register_event<reshade::addon_event::init_swapchain>(on_init_swapchain);
		reshade::register_event<reshade::addon_event::present>(on_present);
		reshade::register_event<reshade::addon_event::finish_present>(on_finish_present);
		log_line(reshade::log::level::info, std::string("BeamNG Performance Suite add-on ") + kVersion + " loaded.");
		break;
	case DLL_PROCESS_DETACH:
		g_run = false;
		// Joining under the loader lock can hang, so let the process end the worker.
		if (g_worker.joinable()) g_worker.detach();
		reshade::unregister_addon(module);
		break;
	}
	return TRUE;
}
