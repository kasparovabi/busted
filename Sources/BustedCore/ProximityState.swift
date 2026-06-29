import Foundation

/// Coarse proximity classification of the paired iPhone, derived from
/// filtered RSSI by `RssiProximityEngine`. Initial state is `.absent`
/// (conservative: arm-by-default until the phone is proven near).
public enum ProximityState: String, Sendable, Equatable {
    case present, weakSignal, absent
}
