// Lire et écrire les propriétés Core Audio.
import CoreAudio
import Foundation

let uidCarte = "fr.sebus.fasttrackultra:0763:2080"
let cleCarte = uidCarte as CFString      // gardée en vie : le HAL reçoit son adresse
let cheminPilote = "/Library/Audio/Plug-Ins/HAL/FastTrackUltra.driver"
func code(_ s: String) -> AudioObjectPropertySelector { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

func adresse(_ s: AudioObjectPropertySelector, _ p: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: s, mScope: p, mElement: kAudioObjectPropertyElementMain)
}
func lireValeur<T>(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ depart: T) -> T? {
    var a = adresse(s), v = depart, n = UInt32(MemoryLayout<T>.size)
    let r = withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(id, &a, 0, nil, &n, $0) }
    return r == noErr ? v : nil
}
@discardableResult
func ecrireValeur<T>(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ valeur: T) -> Bool {
    var a = adresse(s), v = valeur
    return withUnsafePointer(to: &v) { AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<T>.size), $0) } == noErr
}
func lireObjet(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> AnyObject? {
    var a = adresse(s), v: Unmanaged<AnyObject>?, n = UInt32(MemoryLayout<UnsafeRawPointer>.size)
    let r = withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(id, &a, 0, nil, &n, $0) }
    return r == noErr ? v?.takeRetainedValue() : nil
}
func ecrireObjet(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ o: AnyObject) -> Bool {
    ecrireValeur(id, s, Unmanaged.passUnretained(o))
}
