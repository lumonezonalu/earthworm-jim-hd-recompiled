// iOS entry point. SDL3's SDL_main.h redirects main() to SDL_main and boots UIApplicationMain on
// iOS. This configures landscape orientation, prepares the iOS Documents/ sandbox directories, and
// invokes the game's normal entry (main.cpp's main, compiled as ewj_main for iOS):
//   <Documents>/data   the SDK's root (settings, saves, logs, shader cache)
//   <Documents>/game   the player's unpacked game files (imported via Files app or Finder)
//   <Documents>/args.txt  optional extra CLI flags, one per line
#import <Foundation/Foundation.h>

#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

int ewj_main(int argc, char** argv);

static std::filesystem::path GetIOSDocumentsPath() {
  @autoreleasepool {
    NSArray<NSString*>* paths =
        NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    if (paths.count > 0) {
      return std::filesystem::path(paths[0].UTF8String);
    }
    const char* home = std::getenv("HOME");
    if (home && *home) {
      return std::filesystem::path(home) / "Documents";
    }
    return "/tmp";
  }
}

int main(int argc, char* argv[]) {
  // Landscape only, either orientation.
  SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight");

  const std::filesystem::path docs = GetIOSDocumentsPath();
  std::error_code ec;
  std::filesystem::create_directories(docs / "data", ec);
  std::filesystem::create_directories(docs / "game", ec);
  NSLog(@"EWJ: iOS documents root: %s", docs.c_str());

  std::vector<std::string> args;
  args.emplace_back(argc > 0 && argv[0] ? argv[0] : "EarthwormJimHD");
  args.push_back("--app.root=" + (docs / "data").string());
  args.push_back("--game_data_root=" + (docs / "game").string());
  args.push_back("--fullscreen=true");
  args.push_back("--ewj.button_prompts=xbox");
  // Override the SDK’s macOS Cocoa default for the iOS window.
  args.push_back("--ui.sdl.video_driver=uikit");
  // MoltenVK on iOS does not expose geometry shaders or non-solid fill mode; enable SDK fallbacks.
  args.push_back("--vulkan.require_geometry_shader=false");
  args.push_back("--vulkan.require_fill_mode_non_solid=false");
  for (int i = 1; i < argc; ++i) {
    args.emplace_back(argv[i]);
  }
  if (std::ifstream extra(docs / "args.txt"); extra) {
    for (std::string line; std::getline(extra, line);) {
      while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) {
        line.pop_back();
      }
      if (!line.empty()) {
        args.push_back(line);
      }
    }
  }

  std::vector<char*> raw;
  raw.reserve(args.size() + 1);
  for (auto& a : args) {
    raw.push_back(a.data());
  }
  raw.push_back(nullptr);
  return ewj_main(static_cast<int>(args.size()), raw.data());
}
