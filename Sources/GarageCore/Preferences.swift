import Defaults

public extension Defaults.Keys {
    static let proRememberedSession = Key<Bool>("pro.rememberedSession", default: false)
    static let proCustomServerOrigin = Key<String>("pro.customServerOrigin", default: "")
}
