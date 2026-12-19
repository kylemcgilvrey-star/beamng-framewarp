// FrameWarpHub: the link between BeamNG.drive's in-game Frame Warp panel and the Reflex2Warp ReShade add-on.
//
// What it does, from inside the game process (it is a ReShade add-on, loaded next to reflex2warp.addon64):
//   * Panel hotkey (F3 by default): BeamNG's UI cannot see raw keys before a binding exists, so the hub watches the key
//     and bumps "panelSeq" in the status file. The BeamNG mod opens/closes the panel when it sees the number change.
//   * Status: every 250 ms it writes <BeamNG user folder>/settings/framewarp/fw_status.json with what is loaded
//     (Reflex2Warp, NVIDIA's Frame Warp runtime, DLSS), the game's presents per second and Reflex2Warp's settings.
//   * Live settings: the panel writes settings/framewarp/fw_request.json. Reflex2Warp reads Reflex2Warp.ini only when
//     the game starts and has no API, so the hub finds Reflex2Warp's settings block in memory (it checks the block
//     field by field against the known layouts of Reflex2Warp v0.5.x and the next version) and changes the values on
//     the present thread, exactly as Reflex2Warp's own ReShade panel would. It also writes them to Reflex2Warp.ini so
//     they stay. If the layout is not recognised, it only writes the ini, and the status says "applies on restart".
//
// Single-player only. MIT licence (see LICENSE). The settings layout is taken from Reflex2Warp (MIT, JeanueOW).

#include <windows.h>
#include <reshade.hpp>
#include <dxgi1_4.h>
#include <d3d12.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

extern "C" __declspec(dllexport) const char* NAME = "Frame Warp Hub";
extern "C" __declspec(dllexport) const char* DESCRIPTION =
    "Frame Warp for BeamNG: links the in-game Frame Warp panel (F3) to Reflex2Warp and reports its status.";

namespace {

constexpr const char* kHubVersion = "3.1.3";

// ------------------------------------------------------------------------------------------------
// Reflex2Warp settings layouts
// ------------------------------------------------------------------------------------------------
enum class T { B, I, F };  // bool, int, float
struct Field { const char* key; T type; };

// Reflex2Warp v0.5.x (released 2026-12-14), in declaration order. Fields without an ini key are debug-only.
const Field kLayoutV05[] = {
    {"Enabled", T::B}, {"ToggleKey", T::I}, {"CalibrateKey", T::I}, {"TraceKey", T::I},
    {"PresentMode", T::I}, {"PresentFpsCap", T::I}, {"LatencyReduction", T::F},
    {"OutOfBandQueue", T::B}, {"PresentLowLatencyQueue", T::B}, {"PresentQueuedFrames", T::I},
    {"FollowGameCamera", T::B}, {"WarpMovement", T::B}, {"WarpMovementThirdPerson", T::B}, {"ProtectCharacter", T::B},
    {"SensitivityAuto", T::B}, {"SensitivityYaw", T::F}, {"SensitivityPitch", T::F}, {"InvertY", T::B},
    {"AutoFov", T::B}, {"Fov", T::F}, {"FovHorizontal", T::B}, {"MaxAngle", T::F},
    {"UseGameDepth", T::B}, {"PivotMode", T::I}, {"PivotDistance", T::F},
    {"UseReflexMarkers", T::B}, {"PresentsAgo", T::I},
    {"SkipWhenCursorVisible", T::B}, {"SkipWhenCameraIgnoresMouse", T::B}, {"SkipWhenNoDlss", T::B},
    {"HudEnable", T::B}, {"HudStreamline", T::B}, {"HudPatterns", T::B}, {"HudThreshold", T::F}, {"HudDilate", T::I},
    {"HudMaxCoverage", T::F}, {"WeaponMask", T::B}, {"WeaponDepth", T::F},
    {"FrameGenerationSupport", T::B}, {"CleanWarp", T::I}, {"EdgeBlur", T::F}, {"NearExclusion", T::F},
    {"#DebugView", T::I}, {"#TestYaw", T::F},
};
// Reflex2Warp after v0.5.x (main branch, 2026-12-18): adds UE4Camera, drops SkipWhenCameraIgnoresMouse.
const Field kLayoutNext[] = {
    {"Enabled", T::B}, {"ToggleKey", T::I}, {"CalibrateKey", T::I}, {"TraceKey", T::I},
    {"PresentMode", T::I}, {"PresentFpsCap", T::I}, {"LatencyReduction", T::F},
    {"OutOfBandQueue", T::B}, {"PresentLowLatencyQueue", T::B}, {"PresentQueuedFrames", T::I},
    {"FollowGameCamera", T::B}, {"UE4Camera", T::B}, {"WarpMovement", T::B}, {"WarpMovementThirdPerson", T::B},
    {"ProtectCharacter", T::B},
    {"SensitivityAuto", T::B}, {"SensitivityYaw", T::F}, {"SensitivityPitch", T::F}, {"InvertY", T::B},
    {"AutoFov", T::B}, {"Fov", T::F}, {"FovHorizontal", T::B}, {"MaxAngle", T::F},
    {"UseGameDepth", T::B}, {"PivotMode", T::I}, {"PivotDistance", T::F},
    {"UseReflexMarkers", T::B}, {"PresentsAgo", T::I},
    {"SkipWhenCursorVisible", T::B}, {"SkipWhenNoDlss", T::B},
    {"HudEnable", T::B}, {"HudStreamline", T::B}, {"HudPatterns", T::B}, {"HudThreshold", T::F}, {"HudDilate", T::I},
    {"HudMaxCoverage", T::F}, {"WeaponMask", T::B}, {"WeaponDepth", T::F},
    {"FrameGenerationSupport", T::B}, {"CleanWarp", T::I}, {"EdgeBlur", T::F}, {"NearExclusion", T::F},
    {"#DebugView", T::I}, {"#TestYaw", T::F},
};

struct Layout {
    const char* name;
    const Field* fields;
    size_t count;
    std::vector<size_t> offsets;
    size_t size = 0;
};

Layout make_layout(const char* name, const Field* f, size_t n) {
    Layout l{name, f, n, {}, 0};
    size_t off = 0;
    for (size_t i = 0; i < n; ++i) {
        const size_t sz = f[i].type == T::B ? 1 : 4;
        off = (off + sz - 1) / sz * sz;
        l.offsets.push_back(off);
        off += sz;
    }
    l.size = (off + 3) / 4 * 4;
    return l;
}

// Plausible ranges, used to recognise the block in memory (and to clamp what the panel asks for).
struct Range { const char* key; double lo, hi; };
const Range kRanges[] = {
    // Keys can carry modifier bits above the key code (Reflex2Warp's key picker saves e.g. 376 = 0x178), so 0 to 0xFFFF.
    {"ToggleKey", 0, 65535}, {"CalibrateKey", 0, 65535}, {"TraceKey", 0, 65535},
    {"PresentMode", 0, 1}, {"PresentFpsCap", 0, 2000}, {"LatencyReduction", 0, 1}, {"PresentQueuedFrames", 1, 3},
    {"SensitivityYaw", 0.00001, 100}, {"SensitivityPitch", 0.00001, 100}, {"Fov", 10, 179}, {"MaxAngle", 0.5, 90},
    {"PivotMode", 0, 2}, {"PivotDistance", 0, 1000}, {"PresentsAgo", 0, 8}, {"HudThreshold", 0, 1}, {"HudDilate", 0, 16},
    {"HudMaxCoverage", 0, 1}, {"WeaponDepth", 0, 1}, {"CleanWarp", 0, 2}, {"EdgeBlur", 0, 2}, {"NearExclusion", 0, 10},
    {"#DebugView", 0, 2}, {"#TestYaw", -45, 45},
};
const Range* range_of(const char* key) {
    for (const Range& r : kRanges)
        if (!std::strcmp(r.key, key)) return &r;
    return nullptr;
}

// Settings the in-game panel may change live. Everything else stays as Reflex2Warp keeps it.
const char* const kWritable[] = {
    "Enabled", "PresentMode", "PresentFpsCap", "LatencyReduction", "PresentQueuedFrames",
    "WarpMovementThirdPerson", "ProtectCharacter", "SensitivityAuto", "MaxAngle", "SkipWhenCursorVisible",
    "HudEnable", "FrameGenerationSupport", "CleanWarp", "EdgeBlur", "FollowGameCamera",
    "PresentLowLatencyQueue",      // Reflex2Warp rebuilds its presenter queue when this changes
    "SkipWhenCameraIgnoresMouse",  // v0.5 only; the newer layout has no such field and the request is dropped
};
bool writable(const char* key) {
    for (const char* k : kWritable)
        if (!std::strcmp(k, key)) return true;
    return false;
}

// ------------------------------------------------------------------------------------------------
// Paths and small helpers
// ------------------------------------------------------------------------------------------------
HMODULE g_module = nullptr;
std::wstring g_bin64;        // folder of this add-on (the game's Bin64)
std::wstring g_user;         // BeamNG user folder (…\current)
std::wstring g_fwdir;        // g_user\settings\framewarp
int g_panel_key = VK_F3;
bool g_panel_shift = false, g_panel_ctrl = false;
int g_lod_key = VK_F3;             // LOD menu: Ctrl+F3 unless FrameWarpHub.ini says otherwise
bool g_lod_shift = false, g_lod_ctrl = true;
bool g_rtx50 = false;          // from the installer: DLSS Multi Frame Generation (3x and up) needs an RTX 50

std::wstring module_folder(HMODULE m) {
    wchar_t path[MAX_PATH * 2];
    const DWORD n = GetModuleFileNameW(m, path, DWORD(std::size(path)));
    std::wstring p(path, n);
    const size_t slash = p.find_last_of(L"\\/");
    return slash == std::wstring::npos ? L"" : p.substr(0, slash + 1);
}
bool exists(const std::wstring& p) { return GetFileAttributesW(p.c_str()) != INVALID_FILE_ATTRIBUTES; }
std::string utf8(const std::wstring& w) {
    if (w.empty()) return {};
    const int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), int(w.size()), nullptr, 0, nullptr, nullptr);
    std::string s(size_t(n), '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.c_str(), int(w.size()), s.data(), n, nullptr, nullptr);
    return s;
}
std::wstring wide(const char* s) {
    const int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, nullptr, 0);
    std::wstring w(size_t(n > 0 ? n - 1 : 0), L'\0');
    if (n > 1) MultiByteToWideChar(CP_UTF8, 0, s, -1, w.data(), n);
    return w;
}
bool read_file(const std::wstring& path, std::string& out) {
    const HANDLE f = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
                                 OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER size{};
    bool ok = GetFileSizeEx(f, &size) && size.QuadPart < (1 << 20);
    if (ok) {
        out.resize(size_t(size.QuadPart));
        DWORD got = 0;
        ok = size.QuadPart == 0 || (ReadFile(f, out.data(), DWORD(out.size()), &got, nullptr) && got == out.size());
    }
    CloseHandle(f);
    return ok;
}
bool write_file_atomic(const std::wstring& path, const std::string& text) {
    const std::wstring temp = path + L".tmp";
    const HANDLE f = CreateFileW(temp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) return false;
    DWORD written = 0;
    const BOOL ok = WriteFile(f, text.data(), DWORD(text.size()), &written, nullptr);
    CloseHandle(f);
    if (ok && written == text.size() && MoveFileExW(temp.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING)) return true;
    DeleteFileW(temp.c_str());
    return false;
}
std::string json_escape(const std::string& s) {
    std::string o;
    for (char c : s) {
        if (c == '"' || c == '\\') { o += '\\'; o += c; }
        else if (static_cast<unsigned char>(c) < 0x20) o += ' ';
        else o += c;
    }
    return o;
}

void log(reshade::log::level level, const char* fmt, ...) {
    char text[512];
    const int n = std::snprintf(text, sizeof(text), "FrameWarpHub: ");
    va_list args;
    va_start(args, fmt);
    std::vsnprintf(text + n, sizeof(text) - size_t(n), fmt, args);
    va_end(args);
    reshade::log::message(level, text);
}

std::wstring ini_get(const std::wstring& path, const wchar_t* section, const wchar_t* key, const wchar_t* def) {
    wchar_t buf[1024];
    GetPrivateProfileStringW(section, key, def, buf, DWORD(std::size(buf)), path.c_str());
    return buf;
}

// The BeamNG user folder: FrameWarpHub.ini (written by the installer), else %LOCALAPPDATA%\BeamNG\BeamNG.drive\current.
void find_folders() {
    g_bin64 = module_folder(g_module);
    const std::wstring ini = g_bin64 + L"FrameWarpHub.ini";
    g_user = ini_get(ini, L"FrameWarpHub", L"UserFolder", L"");
    if (g_user.empty() || !exists(g_user)) {
        wchar_t local[MAX_PATH];
        const DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", local, MAX_PATH);
        if (n && n < MAX_PATH) g_user = std::wstring(local) + L"\\BeamNG\\BeamNG.drive\\current";
    }
    while (!g_user.empty() && (g_user.back() == L'\\' || g_user.back() == L'/')) g_user.pop_back();
    g_fwdir = g_user + L"\\settings\\framewarp";
    CreateDirectoryW((g_user + L"\\settings").c_str(), nullptr);
    CreateDirectoryW(g_fwdir.c_str(), nullptr);

    // Panel key: "PanelKey=114" (F3) and optional "PanelShift=1" / "PanelCtrl=1".
    g_panel_key = _wtoi(ini_get(ini, L"FrameWarpHub", L"PanelKey", L"114").c_str());
    if (g_panel_key <= 0 || g_panel_key > 254) g_panel_key = VK_F3;
    g_panel_shift = _wtoi(ini_get(ini, L"FrameWarpHub", L"PanelShift", L"0").c_str()) != 0;
    g_panel_ctrl = _wtoi(ini_get(ini, L"FrameWarpHub", L"PanelCtrl", L"0").c_str()) != 0;
    g_rtx50 = _wtoi(ini_get(ini, L"FrameWarpHub", L"Rtx50", L"0").c_str()) != 0;
    // LOD menu key: "LodKey=114" with "LodCtrl=1" (Ctrl+F3) by default.
    g_lod_key = _wtoi(ini_get(ini, L"FrameWarpHub", L"LodKey", L"114").c_str());
    if (g_lod_key <= 0 || g_lod_key > 254) g_lod_key = VK_F3;
    g_lod_shift = _wtoi(ini_get(ini, L"FrameWarpHub", L"LodShift", L"0").c_str()) != 0;
    g_lod_ctrl = _wtoi(ini_get(ini, L"FrameWarpHub", L"LodCtrl", L"1").c_str()) != 0;
}

// ------------------------------------------------------------------------------------------------
// Finding Reflex2Warp's settings in memory
// ------------------------------------------------------------------------------------------------
std::mutex g_mutex;               // guards everything below
uint8_t* g_block = nullptr;       // Reflex2Warp's Settings, when found
HMODULE g_r2w = nullptr;          // the reflex2warp.addon64 that g_block lives in
const Layout* g_layout = nullptr;
std::string g_live_reason = "Reflex2Warp not loaded yet";
std::vector<Layout> g_layouts;

struct Pending { std::string key; double value; };
std::vector<Pending> g_pending;   // values waiting for the present thread
long long g_applied_seq = -1;
std::string g_last_error;

FILETIME g_started{};             // when the hub loaded (the game started)

std::wstring r2w_ini() { return g_bin64 + L"Reflex2Warp.ini"; }

int ini_int(const char* key, int def) {
    const std::wstring v = ini_get(r2w_ini(), L"Reflex2Warp", wide(key).c_str(), L"");
    return v.empty() ? def : _wtoi(v.c_str());
}

bool validate(const uint8_t* p, const Layout& l) {
    // Padding between fields is never written by Reflex2Warp and starts as zero.
    size_t end = 0;
    for (size_t i = 0; i < l.count; ++i) {
        const size_t off = l.offsets[i];
        for (size_t pad = end; pad < off; ++pad)
            if (p[pad] != 0) return false;
        const Field& f = l.fields[i];
        if (f.type == T::B) {
            if (p[off] > 1) return false;
            end = off + 1;
            continue;
        }
        double v;
        if (f.type == T::I) {
            int x;
            std::memcpy(&x, p + off, 4);
            v = x;
        } else {
            float x;
            std::memcpy(&x, p + off, 4);
            if (!std::isfinite(x)) return false;
            v = x;
        }
        if (const Range* r = range_of(f.key))
            if (v < r->lo || v > r->hi) return false;
        end = off + 4;
    }
    for (size_t pad = end; pad < l.size; ++pad)
        if (p[pad] != 0) return false;
    return true;
}

// Looks through Reflex2Warp's writable data for its Settings block. Returns false while it is not loaded.
void fix_keys();
double read_field(const Layout& l, const uint8_t* p, int i);
bool locate() {
    const HMODULE r2w = GetModuleHandleW(L"reflex2warp.addon64");
    if (!r2w) {
        g_live_reason = "Reflex2Warp is not loaded";
        return false;
    }
    const auto* base = reinterpret_cast<const uint8_t*>(r2w);
    const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
    const IMAGE_SECTION_HEADER* sec = IMAGE_FIRST_SECTION(nt);
    const int keys[3] = {ini_int("ToggleKey", 0x77), ini_int("CalibrateKey", 0x78), ini_int("TraceKey", 0x79)};

    // Each layout's own ini key names tell the two versions apart (only v0.5 reads SkipWhenCameraIgnoresMouse, only
    // the next version reads UE4Camera), so only layouts whose key is in the add-on are tried.
    const size_t image_size = nt->OptionalHeader.SizeOfImage;
    auto has_text = [&](const char* text) {
        const size_t n = std::strlen(text);
        const IMAGE_SECTION_HEADER* h = IMAGE_FIRST_SECTION(nt);
        for (WORD s = 0; s < nt->FileHeader.NumberOfSections; ++s, ++h) {
            if (h->Characteristics & IMAGE_SCN_MEM_EXECUTE) continue;
            const size_t start = h->VirtualAddress, size = h->Misc.VirtualSize;
            if (start + size > image_size || size < n) continue;
            const uint8_t* b = base + start;
            for (size_t i = 0; i + n <= size; ++i)
                if (b[i] == static_cast<uint8_t>(text[0]) && !std::memcmp(b + i, text, n)) return true;
        }
        return false;
    };
    const bool old_keys = has_text("SkipWhenCameraIgnoresMouse"), new_keys = has_text("UE4Camera");

    uint8_t* found = nullptr;
    const Layout* found_layout = nullptr;
    int matches = 0;
    for (WORD s = 0; s < nt->FileHeader.NumberOfSections; ++s, ++sec) {
        const bool data = (sec->Characteristics & IMAGE_SCN_MEM_WRITE) && (sec->Characteristics & IMAGE_SCN_CNT_INITIALIZED_DATA) &&
                          !(sec->Characteristics & IMAGE_SCN_MEM_EXECUTE);
        if (!data) continue;
        uint8_t* begin = const_cast<uint8_t*>(base) + sec->VirtualAddress;
        const size_t size = sec->Misc.VirtualSize;
        for (size_t off = 0; off + 128 <= size; off += 4) {
            uint8_t* p = begin + off;
            if (p[0] > 1 || p[1] || p[2] || p[3]) continue;
            int k[3];
            std::memcpy(k, p + 4, 12);
            if (k[0] != keys[0] || k[1] != keys[1] || k[2] != keys[2]) continue;
            for (const Layout& l : g_layouts) {
                const bool is_v05 = &l == &g_layouts[0];
                if ((old_keys || new_keys) && (is_v05 ? !old_keys : !new_keys)) continue;
                if (off + l.size > size || !validate(p, l)) continue;
                ++matches;
                found = p;
                found_layout = &l;
            }
        }
    }
    if (matches == 0) {
        // A Reflex2Warp version this hub doesn't know: Reflex2Warp writes its ini in the order its settings are
        // declared, so build the layout from the ini's key order, and accept it only if exactly one place in
        // memory holds (nearly) the same values as the ini.
        // Built once per session: the hub may still point at these fields after this call.
        static std::vector<std::string> names;
        static std::vector<Field> fields;
        static std::vector<std::string> values;
        static Layout ini_layout;
        static bool built = false;
        std::string text;
        if (!built && read_file(r2w_ini(), text)) {
            bool in = false;
            size_t i = 0;
            while (i < text.size()) {
                size_t e = text.find('\n', i);
                if (e == std::string::npos) e = text.size();
                std::string l = text.substr(i, e - i);
                i = e + 1;
                while (!l.empty() && (l.back() == '\r' || l.back() == ' ')) l.pop_back();
                if (l.empty() || l[0] == ';') continue;
                if (l[0] == '[') { in = l == "[Reflex2Warp]"; continue; }
                if (!in) continue;
                const size_t eq = l.find('=');
                if (eq == std::string::npos) continue;
                names.push_back(l.substr(0, eq));
                values.push_back(l.substr(eq + 1));
            }
        }
        const bool known_start = names.size() >= 8 && names[0] == "Enabled" && names[1] == "ToggleKey" && names[2] == "CalibrateKey" && names[3] == "TraceKey";
        for (size_t k = 0; !built && known_start && k < names.size(); ++k) {
            T t;
            bool known = false;
            for (const Field& f : kLayoutNext) if (names[k] == f.key) { t = f.type; known = true; }
            for (const Field& f : kLayoutV05) if (!known && names[k] == f.key) { t = f.type; known = true; }
            if (!known) t = values[k].find('.') != std::string::npos ? T::F : (values[k] == "0" || values[k] == "1") ? T::B : T::I;
            fields.push_back({names[k].c_str(), t});
        }
        if (known_start) {
            if (!built) ini_layout = make_layout("Reflex2Warp (layout read from Reflex2Warp.ini)", fields.data(), fields.size());
            built = true;
            sec = IMAGE_FIRST_SECTION(nt);
            for (WORD s2 = 0; s2 < nt->FileHeader.NumberOfSections; ++s2, ++sec) {
                const bool data = (sec->Characteristics & IMAGE_SCN_MEM_WRITE) && (sec->Characteristics & IMAGE_SCN_CNT_INITIALIZED_DATA) &&
                                  !(sec->Characteristics & IMAGE_SCN_MEM_EXECUTE);
                if (!data) continue;
                uint8_t* begin = const_cast<uint8_t*>(base) + sec->VirtualAddress;
                const size_t size = sec->Misc.VirtualSize;
                for (size_t off = 0; off + ini_layout.size <= size; off += 4) {
                    uint8_t* p = begin + off;
                    if (p[0] > 1 || p[1] || p[2] || p[3]) continue;
                    int k[3];
                    std::memcpy(k, p + 4, 12);
                    if (k[0] != keys[0] || k[1] != keys[1] || k[2] != keys[2]) continue;
                    if (!validate(p, ini_layout)) continue;
                    size_t same = 0;
                    for (size_t f = 0; f < fields.size(); ++f) {
                        const double v = read_field(ini_layout, p, int(f)), want = std::atof(values[f].c_str());
                        if (std::fabs(v - want) <= 1e-4 * std::max(1.0, std::fabs(want))) ++same;
                    }
                    if (same * 10 >= fields.size() * 9) {  // a few may have changed since start (toggle key, calibration)
                        ++matches;
                        found = p;
                        found_layout = &ini_layout;
                    }
                }
            }
        }
    }
    if (matches == 1) {
        g_block = found;
        g_r2w = r2w;
        g_layout = found_layout;
        g_live_reason.clear();
        log(reshade::log::level::info, "found Reflex2Warp's settings (%s layout); the in-game panel changes them live", found_layout->name);
        fix_keys();
        return true;
    }
    g_live_reason = matches == 0 ? "this Reflex2Warp version isn't recognised - changes apply when the game restarts"
                                 : "Reflex2Warp's settings were ambiguous - changes apply when the game restarts";
    log(reshade::log::level::warning, "%s (%d matches)", g_live_reason.c_str(), matches);
    return false;
}

int field_index(const Layout& l, const char* key) {
    for (size_t i = 0; i < l.count; ++i)
        if (!std::strcmp(l.fields[i].key, key)) return int(i);
    return -1;
}

double read_field(const Layout& l, const uint8_t* p, int i) {
    const size_t off = l.offsets[size_t(i)];
    switch (l.fields[i].type) {
        case T::B: return p[off] ? 1.0 : 0.0;
        case T::I: { int x; std::memcpy(&x, p + off, 4); return x; }
        default: { float x; std::memcpy(&x, p + off, 4); return x; }
    }
}

void write_field(const Layout& l, uint8_t* p, int i, double v) {
    const size_t off = l.offsets[size_t(i)];
    switch (l.fields[i].type) {
        case T::B: p[off] = v != 0.0 ? 1 : 0; break;
        case T::I: { const int x = int(std::lround(v)); std::memcpy(p + off, &x, 4); break; }
        default: { const float x = float(v); std::memcpy(p + off, &x, 4); break; }
    }
}

T type_of(const char* key) {
    for (const Field& f : kLayoutNext)
        if (!std::strcmp(f.key, key)) return f.type;
    for (const Field& f : kLayoutV05)
        if (!std::strcmp(f.key, key)) return f.type;
    return T::F;
}

void save_to_ini(const char* key, double v) {
    wchar_t text[64];
    switch (type_of(key)) {
        case T::B: std::swprintf(text, 64, L"%d", v != 0.0 ? 1 : 0); break;
        case T::I: std::swprintf(text, 64, L"%d", int(std::lround(v))); break;
        default: std::swprintf(text, 64, L"%.6g", v); break;
    }
    WritePrivateProfileStringW(L"Reflex2Warp", wide(key).c_str(), text, r2w_ini().c_str());
}

// Reflex2Warp v0.5 reads its on/off and calibrate keys as plain key codes and ignores any value above 255
// (key_pressed in its warp.cpp). An ini that holds a code with modifier bits, e.g. ToggleKey=376, leaves both keys
// dead: F4 never turns Frame Warp on and F9 never calibrates. Put them back on F4 and F9, live and in the ini.
void fix_keys() {
    if (!g_block || !g_layout) return;
    struct K { const char* key; int fallback; const char* name; };
    const K keys[] = {{"ToggleKey", 0x73, "F4"}, {"CalibrateKey", 0x78, "F9"}};
    for (const K& k : keys) {
        const int i = field_index(*g_layout, k.key);
        if (i < 0) continue;
        const double v = read_field(*g_layout, g_block, i);
        if (v >= 1 && v <= 255) continue;
        write_field(*g_layout, g_block, i, k.fallback);
        save_to_ini(k.key, k.fallback);
        log(reshade::log::level::warning, "%s was %d, which Reflex2Warp can't use as a key; set it to %s", k.key, int(v), k.name);
    }
}

// ------------------------------------------------------------------------------------------------
// Optional ray-traced lighting (NiceGuy Lighting, a screen-space ReShade effect, fed by Vortigern's motion vectors)
// ------------------------------------------------------------------------------------------------
// The installer puts the two effects in reshade-shaders\Shaders\FrameWarpRT only when asked. They stay off until the
// panel turns them on. The hub keeps the choice in settings\framewarp\fw_raytracing.ini [RayTracing] and applies it to every ReShade
// runtime after each effect reload, so it doesn't depend on ReShade's preset.
struct RtState {
    int enabled = 0, mode = 1, quality = 1, debug = 0, reversed = 1, upside = 0;
    double strength = 1.0, depthfade = 0.8;
};
struct RtKey { const char* key; double lo, hi; };
const RtKey kRtKeys[] = {
    {"RTEnabled", 0, 1}, {"RTMode", 0, 1}, {"RTQuality", 0, 4}, {"RTStrength", 0, 3}, {"RTDepthFade", 0, 1},
    {"RTDebug", 0, 1}, {"RTDepthReversed", 0, 1}, {"RTDepthUpsideDown", 0, 1}, {"RTLoadWithGame", 0, 1},
};
const RtKey* rt_key(const char* key) {
    for (const RtKey& k : kRtKeys)
        if (!std::strcmp(k.key, key)) return &k;
    return nullptr;
}
std::mutex g_rt_mutex;              // guards g_rt and g_rt_gen
RtState g_rt;
long long g_rt_gen = 1;             // bumped on every change; each runtime remembers the one it applied
std::atomic<bool> g_rt_installed{false}, g_rt_found{false}, g_rt_on{false};
std::string g_rt_note = "not installed";  // guarded by g_rt_mutex
std::string g_rt_crash;                  // what was being turned on when the game last closed mid-way (guarded by g_rt_mutex)
std::string g_rt_fault;                  // the last crash the recorder saw that time, e.g. "0xC0000005 in nvwgf2umx.dll+0x1A2B3C"
std::string g_rt_failed;                 // why it was last switched off by itself (guarded by g_rt_mutex)
int g_rt_crashes = 0;                    // times in a row ray tracing has closed the game (fw_raytracing.ini Crashes)
bool g_rt_skip_mode = false;
// "Load with the game": the effect files stay in place at start, so ReShade builds them with the others while BeamNG
// starts, and turning ray tracing on only switches them on (no reload of every effect, which crashed with frame
// generation). A start where that stopped BeamNG is caught by rt_preload.txt and the next start goes back to renamed.
bool g_rt_preload = false;               // this session
bool g_rt_preload_failed = false;        // the last start with them loaded didn't get going, so it's off now
bool g_rt_preload_wanted = true;         // the player's choice (fw_raytracing.ini LoadWithGame)
std::atomic<bool> g_rt_preload_ok{false};             // ReShade skips effects that are off, so the two can stay in place and load one at a time
// What ray tracing is doing right now, for the crash recorder (plain buffers: it runs while the game is crashing).
char g_rt_step[128] = "turning ray tracing on";
wchar_t g_crash_path[MAX_PATH] = {};
std::atomic<bool> g_rt_watch{false};
std::atomic<unsigned> g_crash_seq{0};
void* g_veh = nullptr;

// Crash recorder. While ray tracing is being used, a crash that would close the game is written to
// settings\framewarp\fw_crash.txt first: the exception code, the file it happened in and how far into it. The next
// start reads it back and shows it in the panel and in ReShade.log. Eight fixed slots of 128 bytes, newest by number.
void put_hex(char*& o, unsigned long long v, int digits) {
    for (int i = digits - 1; i >= 0; --i) *o++ = "0123456789ABCDEF"[(v >> (i * 4)) & 0xF];
}
void put_str(char*& o, const char* e, const char* t) { while (*t && o < e) *o++ = *t++; }
void crash_record(unsigned long code, void* addr) {
    if (!g_crash_path[0]) return;
    const unsigned seq = g_crash_seq.fetch_add(1);
    char line[128];
    for (char& c : line) c = ' ';
    line[127] = '\n';
    char* o = line;
    char* const e = line + 126;
    put_hex(o, seq, 4);
    put_str(o, e, " 0x");
    put_hex(o, code, 8);
    if (addr) {
        HMODULE m = nullptr;
        GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                           reinterpret_cast<LPCWSTR>(addr), &m);
        wchar_t path[MAX_PATH] = L"";
        if (m) GetModuleFileNameW(m, path, MAX_PATH);
        const wchar_t* base = path;
        for (const wchar_t* q = path; *q; ++q) if (*q == L'\\' || *q == L'/') base = q + 1;  // file name only
        put_str(o, e, " in ");
        if (!*base) put_str(o, e, "unknown");
        for (const wchar_t* q = base; *q && o < e - 20; ++q) *o++ = (*q > 32 && *q < 127) ? char(*q) : '?';
        put_str(o, e, "+0x");
        put_hex(o, (unsigned long long)(reinterpret_cast<char*>(addr) - reinterpret_cast<char*>(m)), m ? 8 : 16);
    }
    put_str(o, e, " during ");
    put_str(o, e, g_rt_step);
    HANDLE h = CreateFileW(g_crash_path, GENERIC_WRITE, FILE_SHARE_READ, nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    LARGE_INTEGER at;
    at.QuadPart = (long long)(seq % 8) * 128;
    SetFilePointerEx(h, at, nullptr, FILE_BEGIN);
    DWORD n = 0;
    WriteFile(h, line, sizeof(line), &n, nullptr);
    FlushFileBuffers(h);
    CloseHandle(h);
}
LONG CALLBACK crash_veh(EXCEPTION_POINTERS* ep) {
    if (!g_rt_watch || !ep || !ep->ExceptionRecord) return EXCEPTION_CONTINUE_SEARCH;
    const unsigned long code = ep->ExceptionRecord->ExceptionCode;
    switch (code) {
        case EXCEPTION_ACCESS_VIOLATION: case EXCEPTION_ILLEGAL_INSTRUCTION: case EXCEPTION_PRIV_INSTRUCTION:
        case EXCEPTION_INT_DIVIDE_BY_ZERO: case EXCEPTION_STACK_OVERFLOW: case EXCEPTION_IN_PAGE_ERROR:
        case 0xC0000374:  // heap corrupted
            crash_record(code, ep->ExceptionRecord->ExceptionAddress);
            break;
        default:
            break;
    }
    return EXCEPTION_CONTINUE_SEARCH;  // only records: the game's own handlers still decide what happens
}
// Reads the recorder's file from last time (newest line), then removes it.
std::string crash_read_last(std::vector<std::string>& all) {
    std::string text;
    if (!g_crash_path[0] || !read_file(g_crash_path, text)) return {};
    DeleteFileW(g_crash_path);
    std::string best;
    unsigned best_seq = 0;
    for (size_t i = 0; i + 128 <= text.size(); i += 128) {
        std::string l = text.substr(i, 127);
        while (!l.empty() && l.back() == ' ') l.pop_back();
        if (l.size() < 6) continue;
        for (char& c : l) if (c == '"' || c == '\\' || static_cast<unsigned char>(c) < 0x20) c = ' ';
        all.push_back(l);
        const unsigned seq = unsigned(std::strtoul(l.substr(0, 4).c_str(), nullptr, 16));
        if (best.empty() || seq >= best_seq) { best_seq = seq; best = l.substr(5); }
    }
    return best;
}
std::atomic<unsigned long long> g_vram_used_mb{0}, g_vram_budget_mb{0};  // published by the worker thread
// Turning ray tracing on goes in steps, and a small file records the step in progress. If the game closes during a
// step, the file is still there on the next start: the panel says so, and the quality goes back to Low.
std::wstring rt_guard_path() { return g_fwdir + L"\\rt_guard.txt"; }
void rt_guard_write(const char* step) {
    std::snprintf(g_rt_step, sizeof(g_rt_step), "%s", step);
    HANDLE h = CreateFileW(rt_guard_path().c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    DWORD n = 0;
    WriteFile(h, step, DWORD(std::strlen(step)), &n, nullptr);
    FlushFileBuffers(h);  // it has to be on disk before the step runs
    CloseHandle(h);
}
void rt_guard_clear() { DeleteFileW(rt_guard_path().c_str()); }
std::string rt_guard_read() {
    HANDLE h = CreateFileW(rt_guard_path().c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) return {};
    char buf[200] = {};
    DWORD n = 0;
    ReadFile(h, buf, sizeof(buf) - 1, &n, nullptr);
    CloseHandle(h);
    std::string t(buf, n);
    for (char& c : t) if (static_cast<unsigned char>(c) < 0x20 || c == '"' || c == '\\') c = ' ';
    return t.empty() ? std::string("turning ray tracing on") : t;
}

// In the BeamNG user folder, so a reinstall (which rewrites FrameWarpHub.ini) keeps the choice.
std::wstring hub_ini() { return g_fwdir + L"\\fw_raytracing.ini"; }
std::wstring rt_dir() { return g_bin64 + L"reshade-shaders\\Shaders\\FrameWarpRT\\"; }
const wchar_t* const kRtEffects[] = {L"NGLighting.fx", L"vort_Motion.fx"};
bool rt_files_present() {
    const std::wstring d = rt_dir();
    for (const wchar_t* fx : kRtEffects)
        if (!exists(d + fx) && !exists(d + fx + L".off")) return false;
    return true;
}
// While ray tracing is off, the two effect files are kept as .fx.off, so ReShade doesn't compile them while BeamNG
// loads (3.0.9 let it, and the game could stay on a black loading screen). They're renamed back, and the effects
// reloaded, only when the player turns ray tracing on. Returns true if any file was renamed.
std::atomic<bool> g_rt_active{false};  // the .fx names are in place for ReShade
bool rt_park(bool park) {
    const std::wstring d = rt_dir();
    bool changed = false;
    for (const wchar_t* fx : kRtEffects) {
        const std::wstring on = d + fx, off = on + L".off";
        const std::wstring& from = park ? on : off;
        const std::wstring& to = park ? off : on;
        if (!exists(from)) continue;
        if (exists(to)) DeleteFileW(to.c_str());
        if (MoveFileExW(from.c_str(), to.c_str(), MOVEFILE_REPLACE_EXISTING)) changed = true;
    }
    return changed;
}
std::wstring rt_preload_path() { return g_fwdir + L"\\rt_preload.txt"; }
// Run once per process (the add-on can load several times while the game creates its devices).
[[maybe_unused]] void rt_preload_decide() {
    const std::wstring path = rt_preload_path();
    const DWORD pid = GetCurrentProcessId();
    std::string text;
    if (exists(path) && read_file(path, text)) {
        const DWORD was = DWORD(std::strtoul(text.c_str(), nullptr, 10));
        if (was == pid) { g_rt_preload = true; return; }  // this game, loaded again
        // A start with the effects in place never got 15 seconds in: go back to keeping them renamed.
        DeleteFileW(path.c_str());
        g_rt_preload_failed = true;
        g_rt_preload_wanted = false;
        WritePrivateProfileStringW(L"RayTracing", L"LoadWithGame", L"0", hub_ini().c_str());
        log(reshade::log::level::warning, "ray tracing: the last start with its effects loaded with the game didn't get going, so they stay renamed at start again");
    }
    if (!g_rt_preload_wanted || !rt_files_present()) return;
    char buf[32];
    std::snprintf(buf, sizeof(buf), "%lu", static_cast<unsigned long>(pid));
    if (write_file_atomic(path, buf)) g_rt_preload = true;
}

void rt_load() {
    const std::wstring ini = hub_ini();
    auto num = [&](const wchar_t* k, double def) {
        const std::wstring v = ini_get(ini, L"RayTracing", k, L"");
        return v.empty() ? def : _wtof(v.c_str());
    };
    std::lock_guard<std::mutex> lock(g_rt_mutex);
    g_rt.enabled = 0;  // always starts off: it's turned on from the panel once the game has loaded
    g_rt.mode = int(num(L"Mode", 1)) != 0;
    g_rt.quality = std::max(0, std::min(4, int(num(L"Quality", 1))));
    g_rt.strength = std::max(0.0, std::min(3.0, num(L"Strength", 1.0)));
    g_rt.depthfade = std::max(0.0, std::min(1.0, num(L"DepthFade", 0.8)));
    g_rt.debug = 0;  // the debug view never survives a restart
    g_rt.reversed = int(num(L"DepthReversed", 1)) != 0;
    g_rt.upside = int(num(L"DepthUpsideDown", 0)) != 0;
    std::swprintf(g_crash_path, MAX_PATH, L"%ls\\fw_crash.txt", g_fwdir.c_str());
    g_rt_crashes = std::max(0, int(num(L"Crashes", 0)));
    g_rt_preload_wanted = int(num(L"LoadWithGame", 1)) != 0;
    g_rt_crash = rt_guard_read();
    std::vector<std::string> faults;
    g_rt_fault = crash_read_last(faults);
    if (g_rt_crash.empty()) g_rt_fault.clear();  // the game closed normally: anything recorded was handled
    else for (const std::string& f : faults) log(reshade::log::level::warning, "ray tracing crash recorder, last session: %s", f.c_str());
    if (!g_rt_crash.empty()) {
        // The game closed while a step was running last time: start again from the cheapest setting, and count it.
        g_rt.quality = 0;
        ++g_rt_crashes;
        WritePrivateProfileStringW(L"RayTracing", L"Quality", L"0", ini.c_str());
        WritePrivateProfileStringW(L"RayTracing", L"Crashes", std::to_wstring(g_rt_crashes).c_str(), ini.c_str());
        rt_guard_clear();
        log(reshade::log::level::warning, "ray tracing closed the game last time during %s%s%s (%d in a row)", g_rt_crash.c_str(),
            g_rt_fault.empty() ? "" : ": ", g_rt_fault.c_str(), g_rt_crashes);
    }
    ++g_rt_gen;
}
void rt_set(const std::string& key, double v) {
    const wchar_t* ini_key = nullptr;
    {
        std::lock_guard<std::mutex> lock(g_rt_mutex);
        if (key == "RTEnabled") { g_rt.enabled = 0; ini_key = L"Enabled"; v = 0; }  // 3.1: ray tracing is out for now
        else if (key == "RTMode") { g_rt.mode = v != 0; ini_key = L"Mode"; }
        else if (key == "RTQuality") { g_rt.quality = int(std::lround(v)); ini_key = L"Quality"; }
        else if (key == "RTStrength") { g_rt.strength = v; ini_key = L"Strength"; }
        else if (key == "RTDepthFade") { g_rt.depthfade = v; ini_key = L"DepthFade"; }
        else if (key == "RTDebug") { g_rt.debug = v != 0; }
        else if (key == "RTDepthReversed") { g_rt.reversed = v != 0; ini_key = L"DepthReversed"; }
        else if (key == "RTDepthUpsideDown") { g_rt.upside = v != 0; ini_key = L"DepthUpsideDown"; }
        else if (key == "RTLoadWithGame") { g_rt_preload_wanted = v != 0; ini_key = L"LoadWithGame"; }
        ++g_rt_gen;
    }
    if (ini_key) {
        wchar_t text[64];
        std::swprintf(text, 64, L"%.4g", v);
        WritePrivateProfileStringW(L"RayTracing", ini_key, text, hub_ini().c_str());
    }
}

struct RtApplied {
    reshade::api::effect_runtime* runtime; long long gen; int reversed, upside; ULONGLONG retry_at;
    int stage;            // 0 not started, 1 motion vectors on, 2 lighting on at Low, 3 your settings, 4 proven this session
    ULONGLONG stage_seen; // when this stage was first seen running (0: not yet)
    int load_asked;       // skip mode: 1 the motion vectors effect asked to load, 2 the lighting effect
    ULONGLONG load_at;
};

// Something went wrong while turning ray tracing on: switch it off, so the game keeps running without it.
void rt_fail(reshade::api::effect_runtime* rt, RtApplied& a, const std::string& why) {
    using namespace reshade::api;
    log(reshade::log::level::warning, "ray tracing switched off: %s", why.c_str());
    if (const effect_technique t = rt->find_technique("NGLighting.fx", "NGLighting"); t.handle) rt->set_technique_state(t, false);
    if (const effect_technique t = rt->find_technique("vort_Motion.fx", "vort_MotionEffects"); t.handle) rt->set_technique_state(t, false);
    rt_guard_clear();
    a.stage = 0;
    a.load_asked = 0;
    a.retry_at = 0;
    g_rt_on = false;
    std::lock_guard<std::mutex> lock(g_rt_mutex);
    g_rt.enabled = 0;
    ++g_rt_gen;
    g_rt_failed = why;
    g_rt_note = "off";
}
std::vector<RtApplied> g_rt_applied;  // present thread only

void rt_apply(reshade::api::effect_runtime* rt, RtApplied& a, const RtState& want) {
    using namespace reshade::api;
    const effect_technique ng = rt->find_technique("NGLighting.fx", "NGLighting");
    const effect_technique mv = rt->find_technique("vort_Motion.fx", "vort_MotionEffects");
    if (g_rt_skip_mode && (ng.handle == 0 || mv.handle == 0)) {
        // ReShade skipped both effects at start. Load them one at a time, only once ray tracing is turned on.
        const ULONGLONG t = GetTickCount64();
        if (!want.enabled) {
            g_rt_found = false;
            g_rt_on = false;
            a.retry_at = 0;
            std::lock_guard<std::mutex> lock(g_rt_mutex);
            g_rt_note = "off";
            return;
        }
        const int which = mv.handle == 0 ? 1 : 2;
        const char* fx = which == 1 ? "vort_Motion.fx" : "NGLighting.fx";
        if (a.load_asked != which) {
            if (which == 1) {
                const std::wstring p = g_crash_path;
                DeleteFileW(p.c_str());  // the recorder starts empty for this session
                g_crash_seq = 0;
            }
            const char* step = which == 1 ? "loading 1 of 2, the motion vectors effect" : "loading 2 of 2, the lighting effect";
            log(reshade::log::level::info, "ray tracing: %s", step);
            rt_guard_write(step);
            g_rt_watch = true;
            rt->set_preprocessor_definition_for_effect(fx, "RESHADE_DEPTH_INPUT_IS_REVERSED", want.reversed ? "1" : "0");
            rt->set_preprocessor_definition_for_effect(fx, "RESHADE_DEPTH_INPUT_IS_UPSIDE_DOWN", want.upside ? "1" : "0");
            rt->reload_effect_next_frame(fx);
            a.load_asked = which;
            a.load_at = t;
            a.reversed = want.reversed;
            a.upside = want.upside;
        } else if (t - a.load_at > 90000) {
            rt_fail(rt, a, std::string("ReShade couldn't build ") + fx + " (its error is in ReShade.log)");
            return;
        }
        a.retry_at = t + 500;
        g_rt_found = false;
        std::lock_guard<std::mutex> lock(g_rt_mutex);
        g_rt_note = which == 1 ? "loading, 1 of 2" : "loading, 2 of 2";
        return;
    }
    if (ng.handle == 0 || mv.handle == 0) {
        // Not compiled yet (ReShade loads effects in the background at start) or not installed: look again soon.
        g_rt_found = false;
        a.retry_at = GetTickCount64() + 2000;
        std::lock_guard<std::mutex> lock(g_rt_mutex);
        g_rt_note = g_rt_installed ? "waiting for ReShade to load the effects" : "not installed";
        return;
    }
    g_rt_found = true;
    // Depth orientation: set per effect, then reload just these two (the handles are gone after that).
    if (a.reversed != want.reversed || a.upside != want.upside) {
        const char* rev = want.reversed ? "1" : "0";
        const char* up = want.upside ? "1" : "0";
        for (const char* fx : {"NGLighting.fx", "vort_Motion.fx"}) {
            char cur[16] = {};
            const bool has = rt->get_preprocessor_definition_for_effect(fx, "RESHADE_DEPTH_INPUT_IS_REVERSED", cur);
            char cur2[16] = {};
            const bool has2 = rt->get_preprocessor_definition_for_effect(fx, "RESHADE_DEPTH_INPUT_IS_UPSIDE_DOWN", cur2);
            const bool same = (has ? !std::strcmp(cur, rev) : want.reversed == 1) && (has2 ? !std::strcmp(cur2, up) : want.upside == 0);
            if (same) continue;
            rt->set_preprocessor_definition_for_effect(fx, "RESHADE_DEPTH_INPUT_IS_REVERSED", rev);
            rt->set_preprocessor_definition_for_effect(fx, "RESHADE_DEPTH_INPUT_IS_UPSIDE_DOWN", up);
            rt->reload_effect_next_frame(fx);
            a.retry_at = 1;  // the reload event will ask again
        }
        a.reversed = want.reversed;
        a.upside = want.upside;
        if (a.retry_at == 1) {
            a.gen = -1;
            std::lock_guard<std::mutex> lock(g_rt_mutex);
            g_rt_note = "reloading the effects with the new depth setting";
            return;
        }
    }
    const ULONGLONG now = GetTickCount64();
    auto set_note = [](const std::string& n) { std::lock_guard<std::mutex> lock(g_rt_mutex); g_rt_note = n; };
    auto order_motion_first = [&] {
        // Motion vectors have to be worked out before the lighting pass reads them.
        std::vector<effect_technique> order;
        rt->enumerate_techniques(nullptr, [&](effect_runtime*, effect_technique t) { order.push_back(t); });
        size_t ing = order.size(), imv = order.size();
        for (size_t i = 0; i < order.size(); ++i) {
            if (order[i].handle == ng.handle) ing = i;
            if (order[i].handle == mv.handle) imv = i;
        }
        if (ing < order.size() && imv < order.size() && imv > ing) {
            order.erase(order.begin() + std::ptrdiff_t(imv));
            order.insert(order.begin() + std::ptrdiff_t(ing), mv);
            rt->reorder_techniques(order.size(), order.data());
        }
    };
    auto uniforms = [&](int quality) {
        if (const effect_uniform_variable u = rt->find_uniform_variable("NGLighting.fx", "GI"); u.handle) rt->set_uniform_value_int(u, want.mode);
        if (const effect_uniform_variable u = rt->find_uniform_variable("NGLighting.fx", "UI_QUALITY_PRESET"); u.handle) rt->set_uniform_value_int(u, quality);
        if (const effect_uniform_variable u = rt->find_uniform_variable("NGLighting.fx", "SatExp"); u.handle)
            rt->set_uniform_value_float(u, 1.0f, float(want.strength));
        if (const effect_uniform_variable u = rt->find_uniform_variable("NGLighting.fx", "depthfade"); u.handle) rt->set_uniform_value_float(u, float(want.depthfade));
        if (const effect_uniform_variable u = rt->find_uniform_variable("NGLighting.fx", "debug"); u.handle) rt->set_uniform_value_uint(u, want.debug ? 1u : 0u);
    };

    if (!want.enabled) {
        rt->set_technique_state(ng, false);
        rt->set_technique_state(mv, false);
        if (a.stage < 4) {  // switched off part-way: start the steps again next time
            if (a.stage > 0) log(reshade::log::level::info, "ray tracing: switched off before the last step finished");
            a.stage = 0;
        }
        rt_guard_clear();
        uniforms(want.quality);
        g_rt_on = false;
        a.retry_at = 0;
        set_note("off");
        return;
    }

    // The first time it's on in a session, turn it on in steps, a few seconds apart: the motion vectors effect, then
    // the lighting at Low quality, then the chosen settings. Each step goes in ReShade.log and in rt_guard.txt first,
    // so if the game closes, the next start (and the log) shows which step it was.
    if (a.stage < 4) {
        // A step counts as running once ReShade has finished creating it and two seconds of frames have passed.
        if (a.stage > 0 && a.stage_seen == 0) { a.stage_seen = now; a.retry_at = now + 2000; return; }
        if (a.stage > 0 && now - a.stage_seen < 2000) { a.retry_at = a.stage_seen + 2000; return; }
        char msg[200];
        switch (a.stage) {
            case 0: {
                // Both effects together need about 170 bytes a pixel of video memory.
                uint32_t w = 0, h = 0;
                rt->get_screenshot_width_and_height(&w, &h);
                const unsigned long long px = (unsigned long long)std::max<uint32_t>(w, 1920) * std::max<uint32_t>(h, 1080);
                const unsigned long long need = px * 170ULL / (1024ULL * 1024ULL) + 64ULL;
                const unsigned long long used = g_vram_used_mb, budget = g_vram_budget_mb;
                if (budget > 0 && used + need > budget) {
                    std::snprintf(msg, sizeof(msg), "not enough video memory (%llu MB free, it needs about %llu MB). Lower the texture quality or DLSS 5 resolution, then try again",
                                  budget > used ? budget - used : 0ULL, need);
                    rt_fail(rt, a, msg);
                    return;
                }
                log(reshade::log::level::info, "ray tracing step 1 of 3: motion vectors (video memory %llu of %llu MB used, about %llu MB needed)", used, budget, need);
                rt_guard_write("step 1 of 3, the motion vectors effect");
                rt->set_technique_state(ng, false);
                rt->set_technique_state(mv, true);
                order_motion_first();
                uniforms(0);
                a.stage = 1;
                a.stage_seen = 0;
                a.retry_at = now + 500;
                g_rt_on = false;
                set_note("turning on, step 1 of 3");
                return;
            }
            case 1:
                log(reshade::log::level::info, "ray tracing step 2 of 3: lighting at Low quality");
                rt_guard_write("step 2 of 3, the lighting effect at Low quality");
                uniforms(0);
                rt->set_technique_state(mv, true);
                rt->set_technique_state(ng, true);
                order_motion_first();
                a.stage = 2;
                a.stage_seen = 0;
                a.retry_at = now + 500;
                g_rt_on = false;
                set_note("turning on, step 2 of 3");
                return;
            case 2:
                log(reshade::log::level::info, "ray tracing step 3 of 3: quality %d, strength %.2f", want.quality, want.strength);
                rt_guard_write("step 3 of 3, your quality setting");
                uniforms(want.quality);
                a.stage = 3;
                a.stage_seen = 0;
                a.retry_at = now + 500;
                g_rt_on = false;
                set_note("turning on, step 3 of 3");
                return;
            default:
                log(reshade::log::level::info, "ray tracing: running");
                // The note stays while it runs (the panel removes it when the game closes normally), so a crash
                // while it's running is counted too.
                rt_guard_write("running");
                a.stage = 4;
                {
                    std::lock_guard<std::mutex> lock(g_rt_mutex);
                    g_rt_crash.clear();
                    g_rt_fault.clear();
                    if (g_rt_crashes) {
                        g_rt_crashes = 0;
                        WritePrivateProfileStringW(L"RayTracing", L"Crashes", L"0", hub_ini().c_str());
                    }
                }
                break;
        }
    }
    rt->set_technique_state(mv, true);
    rt->set_technique_state(ng, true);
    order_motion_first();
    uniforms(want.quality);
    g_rt_on = rt->get_technique_state(ng);
    a.retry_at = 0;
    set_note(g_rt_on ? "on" : "ReShade didn't turn it on");
}

// If the graphics card stops responding (Windows resets it after about two seconds), D3D12 reports the device as
// removed. That ends the game, so say so in ReShade.log first, with the reason.
void rt_check_device(reshade::api::effect_runtime* rt) {
    static bool reported = false;
    static unsigned count = 0;
    if (reported || !g_rt_active || (++count % 30) != 0) return;
    reshade::api::device* dev = rt->get_device();
    if (!dev || dev->get_api() != reshade::api::device_api::d3d12) return;
    auto* d3d = reinterpret_cast<ID3D12Device*>(dev->get_native());
    if (!d3d) return;
    const HRESULT hr = d3d->GetDeviceRemovedReason();
    if (hr == S_OK) return;
    reported = true;
    std::string step;
    {
        std::lock_guard<std::mutex> lock(g_rt_mutex);
        step = g_rt_note;
    }
    log(reshade::log::level::error, "the graphics card stopped responding (device removed, reason 0x%08lX) while ray tracing was %s",
        static_cast<unsigned long>(hr), step.c_str());
}

void on_reshade_present(reshade::api::effect_runtime* rt) {
    if (!rt) return;
    if (g_rt_preload && !g_rt_preload_ok) {
        // Passive: count frames only. After 15 seconds and 600 frames the start with the effects in place worked.
        static ULONGLONG first = 0;
        static unsigned frames = 0;
        const ULONGLONG t = GetTickCount64();
        if (!first) first = t;
        if (++frames >= 600 && t - first >= 15000) {
            g_rt_preload_ok = true;
            DeleteFileW(rt_preload_path().c_str());
            log(reshade::log::level::info, "ray tracing: BeamNG started fine with its effects loaded");
        }
        return;  // touch nothing of ReShade's until then
    }
    rt_check_device(rt);
    RtState want;
    long long gen;
    {
        std::unique_lock<std::mutex> lock(g_rt_mutex, std::try_to_lock);
        if (!lock.owns_lock()) return;
        want = g_rt;
        gen = g_rt_gen;
    }
    RtApplied* a = nullptr;
    for (RtApplied& x : g_rt_applied)
        if (x.runtime == rt) a = &x;
    if (!a) {
        g_rt_applied.push_back({rt, -1, -1, -1, 0, 0, 0, 0, 0});  // -1: check the depth definitions once
        a = &g_rt_applied.back();
    }
    const ULONGLONG now = GetTickCount64();
    const bool retry = a->retry_at > 1 && now >= a->retry_at;
    if (a->gen == gen && !retry) return;
    if (a->retry_at > 1 && !retry) return;
    if (!g_rt_installed && !want.enabled) { a->gen = gen; return; }  // nothing to look for
    if (!want.enabled && !g_rt_active) {  // off and not loaded: nothing to switch
        a->gen = gen;
        g_rt_found = false;
        g_rt_on = false;
        std::lock_guard<std::mutex> lock(g_rt_mutex);
        g_rt_note = "off";
        return;
    }
    if (want.enabled && !g_rt_active && g_rt_preload) {
        g_rt_active = true;  // already loaded with the game: just switch them on, in steps
        g_rt_watch = true;
        DeleteFileW(g_crash_path);
        g_crash_seq = 0;
    }
    if (want.enabled && !g_rt_active) {
        // First time on in this session: put the files back and have ReShade load them. The panel allows this only
        // in a loaded map with frame generation off (every attempt with frame generation on crashed).
        g_rt_active = true;
        if (rt_park(false)) {
            log(reshade::log::level::info, "ray tracing: loading the effects (ReShade reloads every effect)");
            DeleteFileW(g_crash_path);
            g_crash_seq = 0;
            rt_guard_write("loading the ray tracing effects");
            g_rt_watch = true;
            rt->reload_effect_next_frame(nullptr);
            a->gen = gen;
            a->retry_at = GetTickCount64() + 1000;
            std::lock_guard<std::mutex> lock(g_rt_mutex);
            g_rt_note = "loading the effects";
            return;
        }
    }
    a->gen = gen;
    rt_apply(rt, *a, want);
}
void on_reshade_reloaded_effects(reshade::api::effect_runtime* rt) {
    for (RtApplied& x : g_rt_applied)
        if (x.runtime == rt) { x.gen = -1; x.retry_at = 0; }
}
void on_destroy_effect_runtime(reshade::api::effect_runtime* rt) {
    for (size_t i = 0; i < g_rt_applied.size(); ++i)
        if (g_rt_applied[i].runtime == rt) { g_rt_applied.erase(g_rt_applied.begin() + std::ptrdiff_t(i)); break; }
}

// ------------------------------------------------------------------------------------------------
// Requests from the in-game panel (settings/framewarp/fw_request.json, a flat JSON object)
// ------------------------------------------------------------------------------------------------
// {"seq": 12, "set": {"Enabled": true, "LatencyReduction": 0.35}}  - also accepts the values at the top level.
bool parse_request(const std::string& text, long long& seq, std::vector<Pending>& out) {
    seq = -1;
    size_t i = 0;
    auto skip = [&] { while (i < text.size() && (std::isspace(static_cast<unsigned char>(text[i])) || text[i] == ',' || text[i] == ':')) ++i; };
    int depth = 0;
    while (i < text.size()) {
        skip();
        if (i >= text.size()) break;
        const char c = text[i];
        if (c == '{') { ++depth; ++i; continue; }
        if (c == '}') { --depth; ++i; continue; }
        if (c != '"') return false;
        const size_t end = text.find('"', i + 1);
        if (end == std::string::npos) return false;
        const std::string key = text.substr(i + 1, end - i - 1);
        i = end + 1;
        skip();
        if (i >= text.size()) return false;
        if (text[i] == '{') continue;  // "set": { ... }
        double value;
        if (!text.compare(i, 4, "true")) { value = 1; i += 4; }
        else if (!text.compare(i, 5, "false")) { value = 0; i += 5; }
        else {
            char* stop = nullptr;
            value = std::strtod(text.c_str() + i, &stop);
            if (stop == text.c_str() + i) return false;
            i = size_t(stop - text.c_str());
        }
        if (key == "seq") seq = (long long)value;
        else if (const RtKey* k = rt_key(key.c_str())) {
            value = value < k->lo ? k->lo : value > k->hi ? k->hi : value;
            out.push_back({key, value});
        } else if (writable(key.c_str())) {
            if (const Range* r = range_of(key.c_str())) value = value < r->lo ? r->lo : value > r->hi ? r->hi : value;
            out.push_back({key, value});
        }
    }
    return depth == 0 && seq >= 0;
}

void poll_request() {
    // The panel writes this file only when something changes: skip the read while its time and size stay the same.
    static FILETIME last_write{};
    static DWORD last_size = 0;
    static bool seen = false;
    const std::wstring path = g_fwdir + L"\\fw_request.json";
    WIN32_FILE_ATTRIBUTE_DATA fa{};
    if (!GetFileAttributesExW(path.c_str(), GetFileExInfoStandard, &fa)) return;
    // Read anyway once a second, for drives whose file times are coarse.
    static ULONGLONG last_read = 0;
    const ULONGLONG tick = GetTickCount64();
    if (seen && CompareFileTime(&fa.ftLastWriteTime, &last_write) == 0 && fa.nFileSizeLow == last_size && tick - last_read < 1000) return;
    last_read = tick;
    std::string text;
    if (!read_file(path, text)) return;
    long long seq;
    std::vector<Pending> values;
    if (!parse_request(text, seq, values)) return;  // half-written: try again next time
    last_write = fa.ftLastWriteTime;
    last_size = fa.nFileSizeLow;
    seen = true;
    std::lock_guard<std::mutex> lock(g_mutex);
    if (seq == g_applied_seq) return;
    if (g_applied_seq < 0 && !values.empty() && CompareFileTime(&fa.ftLastWriteTime, &g_started) < 0) {
        // First look after the game started: a request left from an earlier session is not replayed. One written
        // since the game started is a real change (the panel's first change on a fresh install) and is applied.
        g_applied_seq = seq;
        return;
    }
    g_applied_seq = seq;
    for (const Pending& p : values) {
        if (rt_key(p.key.c_str())) { rt_set(p.key, p.value); continue; }
        save_to_ini(p.key.c_str(), p.value);
        g_pending.push_back(p);
    }
}

// True while g_block still points into a loaded Reflex2Warp. ReShade can unload and reload add-ons (BeamNG makes
// more than one device at startup), so never touch the block once its module is gone. Call with g_mutex held.
bool block_alive() {
    if (!g_block) return false;
    if (GetModuleHandleW(L"reflex2warp.addon64") != g_r2w) {
        g_block = nullptr;
        g_r2w = nullptr;
        g_live_reason = "Reflex2Warp was reloaded - looking for its settings again";
        return false;
    }
    return true;
}

// ------------------------------------------------------------------------------------------------
// Present thread: hotkey, frame counter, applying values
// ------------------------------------------------------------------------------------------------
std::atomic<long long> g_presents{0};
// -1 unknown, 0 windowed or borderless, 1 exclusive fullscreen. Reflex2Warp's own presentation draws in a window on top
// of the game, which exclusive fullscreen doesn't allow for: there it stutters or flickers (Reflex2Warp README).
std::atomic<int> g_exclusive_fs{-1};
std::atomic<long long> g_panel_seq{0};
std::atomic<long long> g_lod_seq{0};
bool g_lod_down = false;
std::atomic<bool> g_status_now{false};
std::atomic<bool> g_running{false};
std::mutex g_thread_mutex;
HANDLE g_thread = nullptr;
void start_worker();
bool g_key_down = false;
ULONGLONG g_next_locate = 0;

bool game_in_foreground() {
    DWORD pid = 0;
    GetWindowThreadProcessId(GetForegroundWindow(), &pid);
    return pid == GetCurrentProcessId();
}

int g_locate_tries = 0;  // guarded by g_mutex
std::atomic<bool> g_live_flag{false};

bool down(int vk) { return (GetAsyncKeyState(vk) & 0x8000) != 0; }

std::atomic<void*> g_game_hwnd{nullptr};

// The refresh rate of the monitor BeamNG's window is on, for the frame cap that matches frame generation to it.
unsigned refresh_hz_now() {
    HWND w = static_cast<HWND>(g_game_hwnd.load());
    if (!w) return 0;
    HMONITOR m = MonitorFromWindow(w, MONITOR_DEFAULTTONEAREST);
    MONITORINFOEXW mi{};
    mi.cbSize = sizeof(mi);
    if (!m || !GetMonitorInfoW(m, &mi)) return 0;
    DEVMODEW dm{};
    dm.dmSize = sizeof(dm);
    if (!EnumDisplaySettingsW(mi.szDevice, ENUM_CURRENT_SETTINGS, &dm)) return 0;
    return dm.dmDisplayFrequency > 1 ? unsigned(dm.dmDisplayFrequency) : 0;
}

// Asked every few seconds only: the window rarely moves to another monitor. Worker thread only.
unsigned refresh_hz() {
    static unsigned hz = 0;
    static ULONGLONG at = 0;
    const ULONGLONG now = GetTickCount64();
    if (hz == 0 || now - at >= 5000) {
        hz = refresh_hz_now();
        at = now;
    }
    return hz;
}

void on_present(reshade::api::command_queue*, reshade::api::swapchain* swapchain, const reshade::api::rect*, const reshade::api::rect*, uint32_t,
                const reshade::api::rect*) {
    g_presents.fetch_add(1, std::memory_order_relaxed);
    if (swapchain) g_game_hwnd.store(swapchain->get_hwnd(), std::memory_order_relaxed);
    if (swapchain && g_presents.load(std::memory_order_relaxed) % 240 == 1) {
        const auto api = swapchain->get_device()->get_api();
        if (api == reshade::api::device_api::d3d12 || api == reshade::api::device_api::d3d11) {
            BOOL fs = FALSE;
            auto* sc = reinterpret_cast<IDXGISwapChain*>(swapchain->get_native());
            if (sc && SUCCEEDED(sc->GetFullscreenState(&fs, nullptr))) g_exclusive_fs.store(fs ? 1 : 0, std::memory_order_relaxed);
        }
    }
    start_worker();  // first present (or first after a device was destroyed): never from DllMain

    const bool key = down(g_panel_key) && down(VK_SHIFT) == g_panel_shift && down(VK_CONTROL) == g_panel_ctrl && !down(VK_MENU);
    if (key && !g_key_down && game_in_foreground()) {
        g_panel_seq.fetch_add(1);
        g_status_now = true;
    }
    g_key_down = key;
    const bool lod = down(g_lod_key) && down(VK_SHIFT) == g_lod_shift && down(VK_CONTROL) == g_lod_ctrl && !down(VK_MENU);
    if (lod && !g_lod_down && game_in_foreground()) {
        g_lod_seq.fetch_add(1);
        g_status_now = true;
    }
    g_lod_down = lod;

    // Never make a frame wait: if the worker holds the lock (writing the status file), try again next frame.
    std::unique_lock<std::mutex> lock(g_mutex, std::try_to_lock);
    if (!lock.owns_lock()) return;
    block_alive();
    if (!g_block && GetTickCount64() >= g_next_locate) {
        // Reflex2Warp reads its ini on its first present; give it a moment, then look (and retry every few seconds,
        // then every half minute, so a search that keeps failing doesn't cost a frame every few seconds).
        locate();
        g_locate_tries = g_locate_tries + 1;
        g_next_locate = GetTickCount64() + (g_locate_tries < 8 ? 4000 : 30000);
    }
    if (g_pending.empty()) return;
    if (g_block) {
        if (!validate(g_block, *g_layout)) {
            g_block = nullptr;  // something changed underneath us: stop writing
            g_live_reason = "Reflex2Warp's settings moved - changes apply when the game restarts";
        } else {
            for (const Pending& p : g_pending) {
                const int i = field_index(*g_layout, p.key.c_str());
                if (i >= 0) write_field(*g_layout, g_block, i, p.value);
            }
        }
    }
    g_pending.clear();
}

// ------------------------------------------------------------------------------------------------
// Status file
// ------------------------------------------------------------------------------------------------
bool loaded(const wchar_t* dll) { return GetModuleHandleW(dll) != nullptr; }

// The folder NGX loads DLSS from (Frame Warp's nvngx_latewarp.dll has to sit there), with a trailing backslash, or empty.
std::wstring dlss_folder() {
    HMODULE m = GetModuleHandleW(L"nvngx_dlss.dll");
    if (!m) m = GetModuleHandleW(L"nvngx_dlssd.dll");
    if (!m) return L"";
    return module_folder(m);
}

// Video memory: BeamNG's own use and the budget Windows gives it on the NVIDIA card. Read through the system's
// dxgi.dll by full path, because the one in Bin64 is ReShade's proxy. Runs on the worker thread only.
IDXGIAdapter3* g_vram_adapter = nullptr;
bool g_vram_tried = false;

bool vram(unsigned long long& used_mb, unsigned long long& budget_mb) {
    if (!g_vram_tried) {
        g_vram_tried = true;
        wchar_t sys[MAX_PATH];
        const UINT n = GetSystemDirectoryW(sys, MAX_PATH);
        if (n == 0 || n >= MAX_PATH - 12) return false;
        HMODULE dx = LoadLibraryW((std::wstring(sys) + L"\\dxgi.dll").c_str());
        if (!dx) return false;
        using Create = HRESULT(WINAPI*)(REFIID, void**);
        auto create = reinterpret_cast<Create>(reinterpret_cast<void*>(GetProcAddress(dx, "CreateDXGIFactory1")));
        IDXGIFactory1* factory = nullptr;
        if (!create || FAILED(create(__uuidof(IDXGIFactory1), reinterpret_cast<void**>(&factory))) || !factory) return false;
        SIZE_T best = 0;
        IDXGIAdapter1* a = nullptr;
        for (UINT i = 0; factory->EnumAdapters1(i, &a) != DXGI_ERROR_NOT_FOUND; ++i) {
            DXGI_ADAPTER_DESC1 d{};
            IDXGIAdapter3* a3 = nullptr;
            if (SUCCEEDED(a->GetDesc1(&d)) && d.VendorId == 0x10DE && d.DedicatedVideoMemory > best &&
                SUCCEEDED(a->QueryInterface(__uuidof(IDXGIAdapter3), reinterpret_cast<void**>(&a3)))) {
                if (g_vram_adapter) g_vram_adapter->Release();
                g_vram_adapter = a3;
                best = d.DedicatedVideoMemory;
            }
            a->Release();
        }
        factory->Release();
    }
    if (!g_vram_adapter) return false;
    DXGI_QUERY_VIDEO_MEMORY_INFO info{};
    if (FAILED(g_vram_adapter->QueryVideoMemoryInfo(0, DXGI_MEMORY_SEGMENT_GROUP_LOCAL, &info))) return false;
    used_mb = info.CurrentUsage / (1024ULL * 1024ULL);
    budget_mb = info.Budget / (1024ULL * 1024ULL);
    return true;
}

void write_status(double fps) {
    std::string s;
    s.reserve(4096);
    char line[1024];
    FILETIME ft;
    GetSystemTimeAsFileTime(&ft);
    const unsigned long long t = ((unsigned long long)ft.dwHighDateTime << 32 | ft.dwLowDateTime) / 10000000ULL - 11644473600ULL;
    std::snprintf(line, sizeof(line), "{\n\"hub\":\"%s\",\n\"time\":%llu,\n\"pid\":%lu,\n\"panelSeq\":%lld,\n\"panelKey\":%d,\n", kHubVersion, t,
                  GetCurrentProcessId(), g_panel_seq.load(), g_panel_key);
    s += line;
    std::snprintf(line, sizeof(line), "\"panelShift\":%s,\n\"panelCtrl\":%s,\n\"rtx50\":%s,\n\"presentFps\":%.1f,\n", g_panel_shift ? "true" : "false",
                  g_panel_ctrl ? "true" : "false", g_rtx50 ? "true" : "false", fps);
    s += line;
    std::snprintf(line, sizeof(line), "\"reflex2warp\":%s,\n\"latewarpRuntime\":%s,\n\"latewarpFile\":%s,\n\"dlss\":%s,\n\"streamline\":%s,\n",
                  loaded(L"reflex2warp.addon64") ? "true" : "false", loaded(L"nvngx_latewarp.dll") ? "true" : "false",
                  exists(g_bin64 + L"nvngx_latewarp.dll") ? "true" : "false",
                  (loaded(L"nvngx_dlss.dll") || loaded(L"nvngx_dlssnr.dll")) ? "true" : "false",
                  loaded(L"sl.interposer.dll") ? "true" : "false");
    s += line;
    {
        const std::wstring df = dlss_folder();
        std::snprintf(line, sizeof(line), "\"dlssFolderKnown\":%s,\n\"latewarpNextToDlss\":%s,\n\"dlssInBin64\":%s,\n\"lodSeq\":%lld,\n\"lodKey\":%d,\n\"lodCtrl\":%s,\n\"lodShift\":%s,\n",
                      df.empty() ? "false" : "true", (!df.empty() && exists(df + L"nvngx_latewarp.dll")) ? "true" : "false",
                      (!df.empty() && _wcsicmp(df.c_str(), g_bin64.c_str()) == 0) ? "true" : "false", g_lod_seq.load(), g_lod_key,
                      g_lod_ctrl ? "true" : "false", g_lod_shift ? "true" : "false");
        s += line;
    }
    {
        const unsigned hz = refresh_hz();
        if (hz) {
            std::snprintf(line, sizeof(line), "\"refreshHz\":%u,\n", hz);
            s += line;
        }
        const int efs = g_exclusive_fs.load(std::memory_order_relaxed);
        if (efs >= 0) {
            std::snprintf(line, sizeof(line), "\"exclusiveFullscreen\":%s,\n", efs ? "true" : "false");
            s += line;
        }
        unsigned long long used = 0, budget = 0;
        if (vram(used, budget)) {
            g_vram_used_mb = used;
            g_vram_budget_mb = budget;
            std::snprintf(line, sizeof(line), "\"vramUsedMB\":%llu,\n\"vramBudgetMB\":%llu,\n", used, budget);
            s += line;
        }
    }

    // What Reflex2Warp.ini holds, for when the settings aren't live. Read outside the lock (each key opens the file)
    // and at most every two seconds.
    static std::string ini_part;
    static ULONGLONG ini_at = 0;
    if (!g_live_flag.load() && (ini_part.empty() || GetTickCount64() - ini_at >= 2000)) {
        ini_part.clear();
        bool first_ini = true;
        for (const Field& f : kLayoutNext) {
            if (f.key[0] == '#') continue;
            const std::wstring v = ini_get(r2w_ini(), L"Reflex2Warp", wide(f.key).c_str(), L"");
            if (v.empty()) continue;
            const std::string u = utf8(v);
            const double d = std::atof(u.c_str());
            if (f.type == T::B) std::snprintf(line, sizeof(line), "%s\n\"%s\":%s", first_ini ? "" : ",", f.key, d != 0.0 ? "true" : "false");
            else std::snprintf(line, sizeof(line), "%s\n\"%s\":%.6g", first_ini ? "" : ",", f.key, d);
            ini_part += line;
            first_ini = false;
        }
        ini_at = GetTickCount64();
    }

    {
        static ULONGLONG rt_at = 0;
        if (GetTickCount64() - rt_at >= 2000) { g_rt_installed = rt_files_present(); rt_at = GetTickCount64(); }
        std::lock_guard<std::mutex> lock(g_rt_mutex);
        const std::string note = g_rt_installed ? g_rt_note : std::string("not installed");
        std::snprintf(line, sizeof(line),
                      "\"rt\":{\"installed\":%s,\"found\":%s,\"on\":%s,\"enabled\":%s,\"mode\":%d,\"quality\":%d,\"strength\":%.3g,",
                      g_rt_installed ? "true" : "false", g_rt_found ? "true" : "false", g_rt_on ? "true" : "false",
                      g_rt.enabled ? "true" : "false", g_rt.mode, g_rt.quality, g_rt.strength);
        s += line;
        std::snprintf(line, sizeof(line), "\"depthFade\":%.3g,\"debug\":%s,\"depthReversed\":%s,\"depthUpsideDown\":%s,\"crash\":\"%s\",\"fault\":\"%s\",\"crashes\":%d,\"skipMode\":%s,\"preload\":%s,\"preloadWanted\":%s,\"preloadFailed\":%s,\"failed\":\"%s\",\"note\":\"%s\"},\n",
                      g_rt.depthfade, g_rt.debug ? "true" : "false", g_rt.reversed ? "true" : "false", g_rt.upside ? "true" : "false",
                      json_escape(g_rt_crash).c_str(), json_escape(g_rt_fault).c_str(), g_rt_crashes, g_rt_skip_mode ? "true" : "false",
                      (g_rt_preload && g_rt_preload_ok) ? "true" : "false", g_rt_preload_wanted ? "true" : "false",
                      g_rt_preload_failed ? "true" : "false", json_escape(g_rt_failed).c_str(), json_escape(note).c_str());
        s += line;
    }

    std::lock_guard<std::mutex> lock(g_mutex);
    block_alive();
    g_live_flag = g_block != nullptr;
    std::snprintf(line, sizeof(line), "\"live\":%s,\n\"layout\":\"%s\",\n\"liveReason\":\"%s\",\n\"appliedSeq\":%lld,\n", g_block ? "true" : "false",
                  g_layout ? g_layout->name : "", json_escape(g_live_reason).c_str(), g_applied_seq);
    s += line;
    s += "\"settings\":{";
    bool first = true;
    if (block_alive()) {
        for (size_t i = 0; i < g_layout->count; ++i) {
            const Field& f = g_layout->fields[i];
            if (f.key[0] == '#') continue;
            const double v = read_field(*g_layout, g_block, int(i));
            if (f.type == T::B) std::snprintf(line, sizeof(line), "%s\n\"%s\":%s", first ? "" : ",", f.key, v != 0.0 ? "true" : "false");
            else if (f.type == T::I) std::snprintf(line, sizeof(line), "%s\n\"%s\":%d", first ? "" : ",", f.key, int(v));
            else std::snprintf(line, sizeof(line), "%s\n\"%s\":%.6g", first ? "" : ",", f.key, v);
            s += line;
            first = false;
        }
    } else {
        // Not live: report what is in Reflex2Warp.ini (what the next start will use).
        s += ini_part;
    }
    s += "\n}\n}\n";
    write_file_atomic(g_fwdir + L"\\fw_status.json", s);
}

void worker() {
    ULONGLONG last_status = 0, last_count_time = GetTickCount64();
    long long last_count = g_presents.load();
    double fps = 0;
    while (g_running) {
        Sleep(40);
        poll_request();
        const ULONGLONG now = GetTickCount64();
        if (now - last_count_time >= 1000) {
            const long long c = g_presents.load();
            fps = double(c - last_count) * 1000.0 / double(now - last_count_time);
            last_count = c;
            last_count_time = now;
        }
        if (g_status_now.exchange(false) || now - last_status >= 500) {
            write_status(fps);
            last_status = now;
        }
    }
}

// The worker holds its own reference to this DLL and drops it as it exits (FreeLibraryAndExitThread), so the DLL can
// never be unmapped under a running worker, and DllMain never has to wait for it. (Waiting for a thread inside
// DllMain deadlocks on the loader lock: that was the 3.0 startup freeze.)
DWORD WINAPI worker_main(LPVOID) {
    worker();
    FreeLibraryAndExitThread(g_module, 0);
    return 0;
}

void start_worker() {
    if (g_running.load(std::memory_order_relaxed)) return;
    std::lock_guard<std::mutex> lock(g_thread_mutex);
    if (g_running) return;
    if (g_thread) {
        // An earlier worker was told to stop; let it finish first.
        if (WaitForSingleObject(g_thread, 0) != WAIT_OBJECT_0) return;
        CloseHandle(g_thread);
        g_thread = nullptr;
    }
    HMODULE self = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS, reinterpret_cast<LPCWSTR>(&worker_main), &self)) return;
    g_running = true;
    g_thread = CreateThread(nullptr, 0, worker_main, nullptr, 0, nullptr);
    if (!g_thread) {
        g_running = false;
        FreeLibrary(self);
    }
}

// Called when a device or swap chain goes away, before ReShade unloads add-ons. Not under the loader lock.
void stop_worker() {
    std::lock_guard<std::mutex> lock(g_thread_mutex);
    g_running = false;
    if (g_thread && GetThreadId(g_thread) != GetCurrentThreadId()) {
        if (WaitForSingleObject(g_thread, 2000) == WAIT_OBJECT_0) {
            CloseHandle(g_thread);
            g_thread = nullptr;
        }
    }
    std::lock_guard<std::mutex> lock2(g_mutex);
    g_block = nullptr;  // Reflex2Warp may be unloaded next; find it again on the next present
    g_r2w = nullptr;
    g_pending.clear();
    g_next_locate = GetTickCount64() + 1500;
}

void on_destroy_device(reshade::api::device*) { stop_worker(); }
void on_destroy_swapchain(reshade::api::swapchain*, bool resize) {
    if (!resize) { g_game_hwnd.store(nullptr); stop_worker(); }
}

}  // namespace

BOOL APIENTRY DllMain(HMODULE module, DWORD reason, LPVOID reserved) {
    switch (reason) {
        case DLL_PROCESS_ATTACH:
            g_module = module;
            GetSystemTimeAsFileTime(&g_started);
            if (!reshade::register_addon(module)) return FALSE;
            g_layouts.push_back(make_layout("Reflex2Warp 0.5", kLayoutV05, std::size(kLayoutV05)));
            g_layouts.push_back(make_layout("Reflex2Warp 0.6", kLayoutNext, std::size(kLayoutNext)));
            find_folders();
            rt_load();
            g_veh = AddVectoredExceptionHandler(0, crash_veh);
            // Keep the effects renamed until ray tracing is turned on. Every start where ReShade could see them
            // (3.0.9, 3.0.12 and 3.0.14, even with ReShade set to skip them) ended in a black or frozen window, with
            // Streamline reporting an exception on the first frames; every start with them renamed worked.
            g_rt_skip_mode = false;
            // 3.1: ray tracing is out for now. Never load it; keep any earlier copy renamed (the installer removes it).
            DeleteFileW(rt_preload_path().c_str());
            g_rt_preload = false;
            g_rt_preload_wanted = false;
            rt_park(true);
            g_rt_installed = rt_files_present();
            g_rt_active = false;
            g_next_locate = GetTickCount64() + 1500;
            reshade::register_event<reshade::addon_event::present>(on_present);
            reshade::register_event<reshade::addon_event::destroy_swapchain>(on_destroy_swapchain);
            reshade::register_event<reshade::addon_event::destroy_device>(on_destroy_device);
            reshade::register_event<reshade::addon_event::reshade_present>(on_reshade_present);
            reshade::register_event<reshade::addon_event::reshade_reloaded_effects>(on_reshade_reloaded_effects);
            reshade::register_event<reshade::addon_event::destroy_effect_runtime>(on_destroy_effect_runtime);
            // No thread here: it starts on the first present, outside the loader lock.
            log(reshade::log::level::info, "version %s, BeamNG user folder %s", kHubVersion, utf8(g_user).c_str());
            if (g_rt_installed)
                log(reshade::log::level::info, "ray tracing is installed and off; %s", g_rt_preload
                    ? "its effects load with the game and stay off until it's turned on"
                    : "its files stay renamed until it's turned on");
            break;
        case DLL_PROCESS_DETACH:
            if (reserved) break;  // the process is ending: threads are already gone
            // Never wait here. A running worker holds a reference to this DLL, so reaching this point means it has exited.
            g_running = false;
            if (g_veh) { RemoveVectoredExceptionHandler(g_veh); g_veh = nullptr; }
            reshade::unregister_event<reshade::addon_event::destroy_effect_runtime>(on_destroy_effect_runtime);
            reshade::unregister_event<reshade::addon_event::reshade_reloaded_effects>(on_reshade_reloaded_effects);
            reshade::unregister_event<reshade::addon_event::reshade_present>(on_reshade_present);
            reshade::unregister_event<reshade::addon_event::destroy_device>(on_destroy_device);
            reshade::unregister_event<reshade::addon_event::destroy_swapchain>(on_destroy_swapchain);
            reshade::unregister_event<reshade::addon_event::present>(on_present);
            reshade::unregister_addon(module);
            break;
        default:
            break;
    }
    return TRUE;
}
