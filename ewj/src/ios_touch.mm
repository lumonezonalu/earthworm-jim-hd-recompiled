// UIKit owns the buttons. Player one's XInput poll consumes their state.
#import <UIKit/UIKit.h>
#include <SDL3/SDL.h>
#include <rex/logging/logger.h>

#include "ios_touch.h"

#include <atomic>
#include <chrono>
#include <cstdint>

namespace {
// Low bits are held buttons. High bits latch taps shorter than a game poll.
std::atomic<uint32_t> buttons{0};
using Clock = std::chrono::steady_clock;
std::atomic<Clock::time_point> lastGameplayFrame{Clock::time_point::min()};
constexpr int kToggle = 0x10000;
}

@interface EWJTouchPad : UIView
@end

@implementation EWJTouchPad
- (UIButton*)addKey:(NSString*)label mask:(int)mask color:(UIColor*)color {
  UIButton* key = [UIButton buttonWithType:UIButtonTypeCustom];
  key.tag = mask;
  key.titleLabel.font = [UIFont systemFontOfSize:label.length > 2 ? 13 : 22 weight:UIFontWeightBold];
  [key setTitle:label forState:UIControlStateNormal];
  [key setTitleColor:color forState:UIControlStateNormal];
  key.backgroundColor = [UIColor colorWithWhite:0.04 alpha:0.47];
  key.layer.borderWidth = 1.5;
  key.layer.borderColor = [color colorWithAlphaComponent:0.72].CGColor;
  if (mask == kToggle) {
    [key addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventTouchUpInside];
  } else {
    [key addTarget:self action:@selector(down:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [key addTarget:self action:@selector(up:) forControlEvents:UIControlEventTouchUpInside |
        UIControlEventTouchUpOutside | UIControlEventTouchDragExit | UIControlEventTouchCancel];
  }
  [self addSubview:key];
  return key;
}

- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.multipleTouchEnabled = YES;
    UIColor* white = UIColor.whiteColor;
    [self addKey:@"▲" mask:1 color:white];
    [self addKey:@"▼" mask:2 color:white];
    [self addKey:@"◀" mask:4 color:white];
    [self addKey:@"▶" mask:8 color:white];
    [self addKey:@"A" mask:0x1000 color:UIColor.systemMintColor].accessibilityLabel = @"A, Continue";
    [self addKey:@"B" mask:0x2000 color:UIColor.systemPinkColor];
    [self addKey:@"X" mask:0x4000 color:UIColor.systemCyanColor];
    [self addKey:@"Y" mask:0x8000 color:UIColor.systemYellowColor];
    [self addKey:@"START" mask:0x10 color:white].accessibilityLabel = @"Start, Skip";
    UIButton* toggle = [self addKey:@"" mask:kToggle color:white];
    [toggle setImage:[UIImage systemImageNamed:@"gamecontroller.fill"] forState:UIControlStateNormal];
    toggle.tintColor = white;
    toggle.accessibilityLabel = @"Show or hide controls";
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onInactive:)
        name:UIApplicationWillResignActiveNotification object:nil];
  }
  return self;
}

- (void)layoutSubviews {
  [super layoutSubviews];
  CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
  CGFloat size = MAX(44, MIN(58, CGRectGetHeight(safe) * 0.15));
  CGFloat step = size * 0.92;
  CGFloat left = CGRectGetMinX(safe) + size * 1.65, right = CGRectGetMaxX(safe) - size * 1.65;
  CGFloat y = CGRectGetMaxY(safe) - size * 1.6;
  for (UIView* key in self.subviews) {
    CGFloat x = key.tag < 16 ? left : right, cy = y, w = size, h = size;
    switch (key.tag) {
      case 1: case 0x8000: cy -= step; break;
      case 2: case 0x1000: cy += step; break;
      case 4: case 0x4000: x -= step; break;
      case 8: case 0x2000: x += step; break;
      case 0x10: w = 86; h = 44; x = CGRectGetMaxX(safe) - 52; cy = CGRectGetMinY(safe) + 30; break;
      case kToggle: w = h = 44; x = CGRectGetMinX(safe) + 30; cy = CGRectGetMinY(safe) + 30; break;
    }
    key.bounds = CGRectMake(0, 0, w, h);
    key.center = CGPointMake(x, cy);
    key.layer.cornerRadius = h / 2;
  }
}

// Pass touches outside the controls through to the SDL view.
- (UIView*)hitTest:(CGPoint)point withEvent:(UIEvent*)event {
  UIView* hit = [super hitTest:point withEvent:event];
  return hit == self ? nil : hit;
}

- (void)down:(UIButton*)key {
  buttons.fetch_or(uint32_t(key.tag) * 0x10001u);
  key.backgroundColor = [UIColor colorWithWhite:1 alpha:0.55];
}
- (void)up:(UIButton*)key {
  buttons.fetch_and(~uint32_t(key.tag));
  key.backgroundColor = [UIColor colorWithWhite:0.04 alpha:0.47];
}
- (void)onInactive:(NSNotification*)note { [self resetPad]; }
- (void)resetPad {
  for (UIButton* key in self.subviews) [self up:key];
  buttons.store(0);
}
- (void)toggle:(UIButton*)sender {
  [self resetPad];
  for (UIView* key in self.subviews) if (key != sender) key.hidden = !key.hidden;
}
@end

namespace ewj {
void NoteTouchGameplayFrame() {
  lastGameplayFrame.store(Clock::now(), std::memory_order_relaxed);
}

uint16_t TouchButtons() {
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    dispatch_async(dispatch_get_main_queue(), ^{
      int count = 0;
      SDL_Window** windows = SDL_GetWindows(&count);
      for (int i = 0; i < count; ++i) {
        if (SDL_GetWindowFlags(windows[i]) & SDL_WINDOW_HIDDEN) continue;
        UIWindow* window = (__bridge UIWindow*)SDL_GetPointerProperty(
            SDL_GetWindowProperties(windows[i]), SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, nullptr);
        if (!window) continue;
        EWJTouchPad* pad = [[EWJTouchPad alloc] initWithFrame:window.bounds];
        [window addSubview:pad];
        REXLOG_INFO("EWJ: iOS touch controls attached, {} controls", pad.subviews.count);
#if !__has_feature(objc_arc)
        [pad release];
#endif
        break;
      }
      SDL_free(windows);
    });
  });
  const uint32_t value = buttons.fetch_and(0xffffu);
  const uint16_t keys = uint16_t(value | (value >> 16));
  // The actor update stops during menus. Allow slow frames, and latch the
  // mapping for each finger until release so a held key never changes action.
  const bool gameplay = lastGameplayFrame.load(std::memory_order_relaxed) >
                        Clock::now() - std::chrono::milliseconds(200);
  static uint16_t held = 0, inLevel = 0;  // Serialized by g_xam_input.
  inLevel &= keys & held;
  if (gameplay) inLevel |= keys & ~held;
  held = uint16_t(value);
  return MapTouchButtons(inLevel, true) | (keys & ~inLevel);
}
}  // namespace ewj
