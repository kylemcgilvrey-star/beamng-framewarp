#include "settings.h"
#include "common.h"
#include "rs.h"

#include <cstdio>
#include <cstdlib>
#include <string>

namespace r2w {

Settings g_settings;

namespace {
constexpr const char* kSection = "Reflex2Warp";

template <class F>
void each(Settings& s, F&& f) {
    f("Enabled", s.enabled);
    f("ToggleKey", s.toggle_key);
    f("CalibrateKey", s.calibrate_key);
    f("TraceKey", s.trace_key);
    f("PresentMode", s.present_mode);
    f("PresentFpsCap", s.present_fps_cap);
    f("LatencyReduction", s.latency_reduction);
    f("OutOfBandQueue", s.out_of_band_queue);
    f("PresentLowLatencyQueue", s.present_low_latency_queue);
    f("PresentQueuedFrames", s.present_queued_frames);
    f("FollowGameCamera", s.follow_game_camera);
    f("MouseTurns", s.mouse_turns);
    f("BeamNGDefaults", s.bng_defaults);
    f("UE4Camera", s.ue4_camera);
    f("WarpMovement", s.warp_movement);
    f("WarpMovementThirdPerson", s.warp_movement_third_person);
    f("ProtectCharacter", s.protect_character);
    f("SensitivityAuto", s.sens_auto);
    f("SensitivityYaw", s.sens_yaw);
    f("SensitivityPitch", s.sens_pitch);
    f("InvertY", s.invert_y);
    f("AutoFov", s.auto_fov);
    f("Fov", s.fov);
    f("FovHorizontal", s.fov_horizontal);
    f("MaxAngle", s.max_angle);
    f("UseGameDepth", s.use_depth);
    f("PivotMode", s.pivot_mode);
    f("PivotDistance", s.pivot_distance);
    f("UseReflexMarkers", s.use_markers);
    f("PresentsAgo", s.presents_ago);
    f("SkipWhenCursorVisible", s.skip_when_cursor);
    f("SkipWhenNoDlss", s.skip_when_no_dlss);
    f("HudEnable", s.hud_enable);
    f("HudStreamline", s.hud_streamline);
    f("HudPatterns", s.hud_patterns);
    f("HudThreshold", s.hud_threshold);
    f("HudDilate", s.hud_dilate);
    f("HudMaxCoverage", s.hud_max_coverage);
    f("WeaponMask", s.weapon_mask);
    f("WeaponDepth", s.weapon_depth);
    f("FrameGenerationSupport", s.fg_support);
    f("CleanWarp", s.clean_warp);
    f("EdgeBlur", s.edge_blur);
    f("NearExclusion", s.near_exclude);
}

// Reflex2Warp.ini next to the add-on's file (the game's folder; see module_folder).
const std::wstring& ini_path() {
    static const std::wstring path = module_folder(self_module()) + L"BNGFrameWarp.ini";
    return path;
}

bool exists(const std::wstring& path) { return GetFileAttributesW(path.c_str()) != INVALID_FILE_ATTRIBUTES; }

void parse(const char* text, bool& v) { v = std::atoi(text) != 0; }
void parse(const char* text, int& v) { v = std::atoi(text); }
void parse(const char* text, float& v) { v = float(std::atof(text)); }
void format(char* out, size_t n, bool v) { std::snprintf(out, n, "%d", v ? 1 : 0); }
void format(char* out, size_t n, int v) { std::snprintf(out, n, "%d", v); }
void format(char* out, size_t n, float v) { std::snprintf(out, n, "%.6g", double(v)); }

}  // namespace

void load_settings() {
    std::wstring path = ini_path();
    // Earlier versions saved it in the folder the Windows loader lists for the add-on, which a mod loader may have
    // pointed elsewhere (REFramework's "_storage_"): read that one and save it next to the add-on.
    const std::wstring listed = listed_module_folder(self_module());
    bool moved = !exists(path) && !listed.empty() && exists(listed + L"Reflex2Warp.ini");
    if (moved) path = listed + L"Reflex2Warp.ini";
    // BeamNG Frame Warp: take over the settings (and mouse calibration) of a Reflex2Warp set up before.
    const std::wstring old_r2w = module_folder(self_module()) + L"Reflex2Warp.ini";
    bool from_r2w = false;
    if (!moved && !exists(path) && exists(old_r2w)) { path = old_r2w; moved = true; from_r2w = true; }
    if (exists(path)) {
        g_settings.bng_defaults = 0;  // stays 0 when the file predates the BeamNG defaults
        each(g_settings, [&](const char* key, auto& value) {
            wchar_t wkey[64], wtext[64];
            MultiByteToWideChar(CP_UTF8, 0, key, -1, wkey, 64);
            if (!GetPrivateProfileStringW(L"Reflex2Warp", wkey, L"", wtext, 64, path.c_str())) return;
            char text[64];
            WideCharToMultiByte(CP_UTF8, 0, wtext, -1, text, sizeof(text), nullptr, nullptr);
            parse(text, value);
        });
        // F8 drops the camera at the car in BeamNG, so a carried-over F8 toggle moves to F6.
        if (from_r2w && g_settings.toggle_key == 0x77) g_settings.toggle_key = 0x75;
        // BeamNG defaults, once over a file from Reflex2Warp or an earlier BeamNG Frame Warp: on, half latency
        // reduction (0 only smooths between frames), mouse followed through the game's camera, warp with FG.
        if (g_settings.bng_defaults < 1) {
            g_settings.bng_defaults = 1;
            g_settings.enabled = true;
            g_settings.latency_reduction = 0.5f;
            g_settings.mouse_turns = false;
            g_settings.fg_support = true;
            moved = true;  // save below
            logf(Log::info, "settings: BeamNG defaults applied (on, latency reduction 50%%, mouse through the game's camera)");
        }
        if (moved) {
            save_settings();
            logf(Log::info, "settings: read %s, saved to %s from now on", utf8(path).c_str(), utf8(ini_path()).c_str());
        }
        return;
    }
    // Earlier versions kept the settings in ReShade.ini.
    each(g_settings, [](const char* key, auto& value) {
        auto v = value;
        if (reshade::get_config_value(nullptr, kSection, key, v)) value = v;
    });
}

void save_settings() {
    std::string text = "[Reflex2Warp]\r\n";
    each(g_settings, [&](const char* key, auto& value) {
        char v[64];
        format(v, sizeof(v), value);
        text += key;
        text += '=';
        text += v;
        text += "\r\n";
    });
    // Written in one go (fast enough for the present thread), through a temporary file.
    const std::wstring path = ini_path(), temp = path + L".tmp";
    const HANDLE f = CreateFileW(temp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE) return;
    DWORD written = 0;
    const BOOL ok = WriteFile(f, text.data(), DWORD(text.size()), &written, nullptr);
    CloseHandle(f);
    if (ok && written == text.size())
        MoveFileExW(temp.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING);
    else
        DeleteFileW(temp.c_str());
}

// ---------------------------------------------------------------- BeamNG Performance Suite control

void poll_external_control() {
    static int64_t last_check = 0;
    static uint64_t last_write = 0;
    static double last_seq = -1;
    const int64_t now = GetTickCount64();
    if (now - last_check < 250) return;
    last_check = now;
    const std::wstring path = module_folder(self_module()) + L"BNGFrameWarp.control.ini";
    WIN32_FILE_ATTRIBUTE_DATA d;
    if (!GetFileAttributesExW(path.c_str(), GetFileExInfoStandard, &d)) return;
    const uint64_t t = (uint64_t(d.ftLastWriteTime.dwHighDateTime) << 32) | d.ftLastWriteTime.dwLowDateTime;
    if (t == last_write) return;
    last_write = t;
    wchar_t text[64];
    auto read = [&](const wchar_t* key, wchar_t* out) {
        return GetPrivateProfileStringW(L"Control", key, L"", out, 64, path.c_str()) > 0;
    };
    if (!read(L"Seq", text)) return;
    const double seq = _wtof(text);
    if (seq == last_seq) return;
    last_seq = seq;
    bool changed = false;
    if (read(L"Enabled", text)) { const bool v = _wtoi(text) != 0; changed |= v != g_settings.enabled; g_settings.enabled = v; }
    if (read(L"LatencyReduction", text)) {
        float v = float(_wtof(text));
        v = v < 0 ? 0 : (v > 1 ? 1 : v);
        changed |= v != g_settings.latency_reduction;
        g_settings.latency_reduction = v;
    }
    if (read(L"EdgeBlur", text)) {
        float v = float(_wtof(text));
        v = v < 0 ? 0 : (v > 2 ? 2 : v);
        changed |= v != g_settings.edge_blur;
        g_settings.edge_blur = v;
    }
    if (read(L"CleanWarp", text)) {
        int v = _wtoi(text);
        v = v < 0 ? 0 : (v > 2 ? 2 : v);
        changed |= v != g_settings.clean_warp;
        g_settings.clean_warp = v;
    }
    if (read(L"MouseTurns", text)) {
        const bool v = _wtoi(text) != 0;
        changed |= v != g_settings.mouse_turns;
        g_settings.mouse_turns = v;
    }
    if (read(L"FrameGenerationSupport", text)) {
        const bool v = _wtoi(text) != 0;
        changed |= v != g_settings.fg_support;
        g_settings.fg_support = v;
    }
    if (changed) {
        save_settings();
        logf(Log::info, "settings: applied from the Performance Suite menu (enabled %d, latency reduction %.2f, edge blur %.2f, clean warp %d, with frame generation %d, raw mouse %d)",
             g_settings.enabled ? 1 : 0, double(g_settings.latency_reduction), double(g_settings.edge_blur), g_settings.clean_warp, g_settings.fg_support ? 1 : 0,
             g_settings.mouse_turns ? 1 : 0);
    }
}

}  // namespace r2w
