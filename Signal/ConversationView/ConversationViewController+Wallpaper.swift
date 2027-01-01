//
// Copyright 2021 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

extension ConversationViewController {
    func setUpWallpaper() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(wallpaperDidChange),
            name: WallpaperStore.wallpaperDidChangeNotification,
            object: nil,
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(wallpaperDidChange),
            name: ChatMessageStyle.didChange,
            object: nil,
        )
        if conversationStyle.usesPlainMessages != (ChatMessageStyle.current == .plain) {
            updateWallpaperViewBuilder()
            chatColorDidChange()
        } else {
            updateWallpaperView()
        }
    }

    @objc
    private func wallpaperDidChange(_ notification: Notification) {
        guard notification.object == nil || (notification.object as? String) == thread.uniqueId else { return }
        updateWallpaperViewBuilder()
        chatColorDidChange() // Changing the wallpaper might change the ChatColor.
    }

    private func updateWallpaperViewBuilder() {
        viewState.wallpaperViewBuilder = SSKEnvironment.shared.databaseStorageRef.read { tx in Self.loadWallpaperViewBuilder(for: thread, tx: tx) }
        updateWallpaperView()
    }

    func updateWallpaperView() {
        let plain = ChatMessageStyle.current == .plain
        backgroundContainer.set(wallpaperView: plain ? nil : viewState.wallpaperViewBuilder?.build())
        if plain { backgroundContainer.backgroundColor = ChatMessageStyle.plainBackground }
    }
}
