import Foundation

/// Token gate shared by serial capture engine and synthetic tests.
final class CameraPermissionGate:@unchecked Sendable {
    private let lock=NSLock()
    private var desired:Int?
    func permit(_ token:Int){lock.lock();desired=token;lock.unlock()}
    func allowed(_ token:Int)->Bool{lock.lock();defer{lock.unlock()};return desired==token}
    func revoke(){lock.lock();desired=nil;lock.unlock()}
}
