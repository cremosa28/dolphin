// Copyright 2022 DolphiniOS Project
// SPDX-License-Identifier: GPL-2.0-or-later

#import "GraphicsAspectRatioViewController.h"

#import "Core/Config/GraphicsSettings.h"
#import "VideoCommon/VideoConfig.h"

#include <array>
#include <cstddef>

namespace
{
// Keep the iOS storyboard row order independent of the core enum.
constexpr std::array<AspectMode, 4> kAspectModes = {
    AspectMode::Auto, AspectMode::ForceWide, AspectMode::ForceStandard, AspectMode::Stretch};
}

@implementation GraphicsAspectRatioViewController {
  NSInteger _lastSelected;
}

- (void)viewWillAppear:(BOOL)animated {
  [super viewWillAppear:animated];

  _lastSelected = NSNotFound;
  const auto current = Config::Get(Config::GFX_ASPECT_RATIO);
  for (std::size_t i = 0; i < kAspectModes.size(); ++i) {
    if (kAspectModes[i] == current) {
      _lastSelected = static_cast<NSInteger>(i);
      break;
    }
  }

  for (NSInteger row = 0; row < static_cast<NSInteger>(kAspectModes.size()); ++row) {
    UITableViewCell* cell = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0]];
    cell.accessoryType = row == _lastSelected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
  }
}

- (void)tableView:(UITableView*)tableView didSelectRowAtIndexPath:(NSIndexPath*)indexPath {
  if (indexPath.row < 0 || static_cast<std::size_t>(indexPath.row) >= kAspectModes.size()) return;

  if (_lastSelected != indexPath.row) {
    Config::SetBaseOrCurrent(Config::GFX_ASPECT_RATIO, kAspectModes[static_cast<std::size_t>(indexPath.row)]);

    UITableViewCell* cell = [tableView cellForRowAtIndexPath:indexPath];
    cell.accessoryType = UITableViewCellAccessoryCheckmark;

    if (_lastSelected != NSNotFound) {
      UITableViewCell* oldCell = [tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:_lastSelected inSection:0]];
      oldCell.accessoryType = UITableViewCellAccessoryNone;
    }
    _lastSelected = indexPath.row;
  }

  [tableView deselectRowAtIndexPath:indexPath animated:true];
}

@end
