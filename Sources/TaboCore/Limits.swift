import Foundation

/// Other apps choose their own titles and window sizes, so both have limits here.
public enum Limits {
    public static let longestText = 300
    /// Far wider than any card shows.
    public static let widestPicture = 4096.0

    /// Short enough to lay out quickly, on one line.
    public static func text(_ text: String) -> String {
        String(text.prefix(longestText).map { $0.isNewline ? " " : $0 })
    }

    /// The pixels for a picture of a window, or nil if it has no usable size.
    public static func picture(of size: CGSize, height: CGFloat) -> (width: Int, height: Int)? {
        guard size.width.isFinite, size.height.isFinite, height.isFinite, size.width > 1, size.height > 1, height > 0 else { return nil }
        return (max(1, Int(min(size.width / size.height * height, widestPicture))), max(1, Int(min(height, widestPicture))))
    }
}
