#pragma once

#include <cstdint>

namespace ewj {
void NoteTouchGameplayFrame();
uint16_t TouchButtons();

// XInput masks. Keep the original controls in menus, cutscenes and vehicle stages.
constexpr uint16_t MapTouchButtons(uint16_t keys, bool gameplay) {
  if (!gameplay) return keys;
  constexpr uint16_t up = 0x0001, rb = 0x0200, a = 0x1000, x = 0x4000, y = 0x8000;
  uint16_t result = keys & ~(up | a | y);
  if (keys & up) result |= a;       // Jump, or hold to glide.
  if (keys & a) result |= rb;       // Switch weapons.
  if (keys & y) result |= up | x;   // Aim up and fire.
  return result;
}
}  // namespace ewj
