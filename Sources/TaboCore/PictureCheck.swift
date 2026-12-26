import Foundation

/// Tells a real picture of a window from the blank ones macOS sometimes
/// returns for windows that are not on screen.
public enum PictureCheck {
    /// Pictures are judged from a small copy of this size.
    public static let sampleWidth = 48, sampleHeight = 32

    /// `rgba` is the small copy, 4 bytes a pixel. `width` and `height` are the
    /// size of the picture itself.
    public static func isReal(rgba: [UInt8], width: Int, height: Int) -> Bool {
        guard width >= 32, height >= 32, rgba.count >= 4, rgba.count % 4 == 0 else { return false }
        let count = rgba.count / 4
        var clear = 0, darkest = [255, 255, 255], brightest = [0, 0, 0]
        for pixel in 0..<count {
            guard rgba[pixel * 4 + 3] > 25 else { clear += 1; continue }
            for channel in 0..<3 {
                let value = Int(rgba[pixel * 4 + channel])
                darkest[channel] = min(darkest[channel], value)
                brightest[channel] = max(brightest[channel], value)
            }
        }
        guard clear * 2 < count else { return false }
        // Even an empty document has a title bar. One flat colour is no window.
        return (0..<3).contains { brightest[$0] - darkest[$0] > 6 }
    }
}
