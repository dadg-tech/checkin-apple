import Defaults
import GarageCore

extension GarageTool: Defaults.Serializable {}

extension Defaults.Keys {
    static let recoveryAutomaticBackups = Key<Bool>("recoveryAutomaticBackups", default: false)
    static let cloudSync = Key<Bool>("sync", default: false)
    static let homeMetrics = Key<Bool>("home.metrics", default: true)
    static let homeActions = Key<Bool>("home.actions", default: true)
    static let homeMaintenance = Key<Bool>("home.maintenance", default: true)
    static let homeRecent = Key<Bool>("home.recent", default: true)
    static let homeFavorite = Key<GarageTool>("home.favorite", default: .passport)
    static let headlights = Key<Bool>("headlights", default: true)
    static let showQuickMenu = Key<Bool>("showQuickMenu", default: true)
    static let showWidgetData = Key<Bool>("showWidgetData", default: false)
    static let garageSpotlight = Key<Bool>("garageSpotlight", default: false)
    static let spotlightIssue = Key<Bool>("spotlightIssue", default: false)
    static let appearance = Key<Int>("appearance", default: 0)
    static let requireUnlock = Key<Bool>("requireUnlock", default: false)
    static let distanceUnit = Key<String>("units.distance", default: DistanceUnit.km.rawValue)
    static let volumeUnit = Key<String>("units.volume", default: VolumeUnit.liters.rawValue)
    static let economyUnit = Key<String>("units.economy", default: EconomyUnit.lPer100KM.rawValue)
    static let tripShowCost = Key<Bool>("trip.showCost", default: false)
    static let maintenanceReminders = Key<Bool>(MaintenanceNotifications.preferenceKey, default: false)
}
