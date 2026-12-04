import RecompSaves
import RecompLauncherUI
import RecompGamepadUI

public extension LauncherItem {
    /// "Sync saves", for the launcher's System settings on iPhone, iPad and Mac (nil on Apple TV, which has no
    /// Files app). Append it next to the settings rows: `if let row = LauncherItem.syncSavesFolder { rows.append(row) }`.
    /// The row redraws through `SettingsMenu.shared`, which the launcher view already observes.
    static var syncSavesFolder: LauncherItem? {
        let sync = RecompSaveSync.shared
        guard sync.canChooseFolder else { return nil }
        return LauncherItem("sync-saves", "Sync saves", detail: sync.settingDetail,
                            icon: "arrow.triangle.2.circlepath", group: "System") {
            sync.chooseFolder { changed in if changed { SettingsMenu.shared.objectWillChange.send() } }
        }
    }
}
