import Foundation

/// Built-in analog film emulation presets rendered live via Metal & CoreImage.
public enum FilmPreset: String, CaseIterable, Identifiable, Sendable {
    case clean
    case warmGold
    case portra400
    case kodachrome64
    case cineCool
    case cinestill800T
    case tokyoNight
    case velvia50
    case softPastel
    case matteFade
    case bwClassic
    case noirHP5

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .clean: return "Clean"
        case .warmGold: return "Warm Gold"
        case .portra400: return "Portra 400"
        case .kodachrome64: return "Kodachrome 64"
        case .cineCool: return "Cine Cool"
        case .cinestill800T: return "CineStill 800T"
        case .tokyoNight: return "Tokyo Night"
        case .velvia50: return "Velvia 50"
        case .softPastel: return "Soft Pastel"
        case .matteFade: return "Matte Fade"
        case .bwClassic: return "B&W Classic"
        case .noirHP5: return "Noir HP5"
        }
    }

    public var cubeResourceName: String? {
        switch self {
        case .clean: return nil
        case .warmGold: return "warm_gold"
        case .portra400: return "portra_400"
        case .kodachrome64: return "kodachrome_64"
        case .cineCool: return "cine_cool"
        case .cinestill800T: return "cinestill_800t"
        case .tokyoNight: return "tokyo_night"
        case .velvia50: return "fuji_velvia"
        case .softPastel: return "soft_pastel"
        case .matteFade: return "matte_vintage"
        case .bwClassic: return "bw_classic"
        case .noirHP5: return "noir_hp5"
        }
    }
}
