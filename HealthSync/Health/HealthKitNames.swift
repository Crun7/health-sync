import HealthKit

// Stable English names for HealthKit enums, used as JSON values.

extension HKWorkoutActivityType {
    var jsonName: String {
        switch self {
        case .running: "running"
        case .walking: "walking"
        case .hiking: "hiking"
        case .cycling: "cycling"
        case .swimming: "swimming"
        case .rowing: "rowing"
        case .elliptical: "elliptical"
        case .stairClimbing: "stairClimbing"
        case .traditionalStrengthTraining: "traditionalStrengthTraining"
        case .functionalStrengthTraining: "functionalStrengthTraining"
        case .coreTraining: "coreTraining"
        case .highIntensityIntervalTraining: "highIntensityIntervalTraining"
        case .crossTraining: "crossTraining"
        case .mixedCardio: "mixedCardio"
        case .jumpRope: "jumpRope"
        case .yoga: "yoga"
        case .pilates: "pilates"
        case .flexibility: "flexibility"
        case .mindAndBody: "mindAndBody"
        case .cooldown: "cooldown"
        case .preparationAndRecovery: "preparationAndRecovery"
        case .dance: "dance"
        case .boxing: "boxing"
        case .kickboxing: "kickboxing"
        case .martialArts: "martialArts"
        case .climbing: "climbing"
        case .basketball: "basketball"
        case .soccer: "soccer"
        case .tennis: "tennis"
        case .badminton: "badminton"
        case .tableTennis: "tableTennis"
        default: "other_\(rawValue)"
        }
    }
}

extension HKStateOfMind.Kind {
    var jsonName: String {
        switch self {
        case .momentaryEmotion: "momentaryEmotion"
        case .dailyMood: "dailyMood"
        @unknown default: "unknown_\(rawValue)"
        }
    }
}

extension HKStateOfMind.Label {
    var jsonName: String {
        switch self {
        case .amazed: "amazed"
        case .amused: "amused"
        case .angry: "angry"
        case .annoyed: "annoyed"
        case .anxious: "anxious"
        case .ashamed: "ashamed"
        case .brave: "brave"
        case .calm: "calm"
        case .confident: "confident"
        case .content: "content"
        case .disappointed: "disappointed"
        case .discouraged: "discouraged"
        case .disgusted: "disgusted"
        case .drained: "drained"
        case .embarrassed: "embarrassed"
        case .excited: "excited"
        case .frustrated: "frustrated"
        case .grateful: "grateful"
        case .guilty: "guilty"
        case .happy: "happy"
        case .hopeful: "hopeful"
        case .hopeless: "hopeless"
        case .indifferent: "indifferent"
        case .irritated: "irritated"
        case .jealous: "jealous"
        case .joyful: "joyful"
        case .lonely: "lonely"
        case .overwhelmed: "overwhelmed"
        case .passionate: "passionate"
        case .peaceful: "peaceful"
        case .proud: "proud"
        case .relieved: "relieved"
        case .sad: "sad"
        case .satisfied: "satisfied"
        case .scared: "scared"
        case .stressed: "stressed"
        case .surprised: "surprised"
        case .worried: "worried"
        @unknown default: "unknown_\(rawValue)"
        }
    }
}

extension HKStateOfMind.Association {
    var jsonName: String {
        switch self {
        case .community: "community"
        case .currentEvents: "currentEvents"
        case .dating: "dating"
        case .education: "education"
        case .family: "family"
        case .fitness: "fitness"
        case .friends: "friends"
        case .health: "health"
        case .hobbies: "hobbies"
        case .identity: "identity"
        case .money: "money"
        case .partner: "partner"
        case .selfCare: "selfCare"
        case .spirituality: "spirituality"
        case .tasks: "tasks"
        case .travel: "travel"
        case .work: "work"
        case .weather: "weather"
        @unknown default: "unknown_\(rawValue)"
        }
    }
}
