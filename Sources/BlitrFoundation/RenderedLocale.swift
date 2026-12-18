import Foundation

/// The device locale of the render (`--locale`, en_US by default).
///
/// On a Mac the runner makes it Foundation's `Locale.current` (Runner.applyLocale). Foundation on Linux has no way
/// to change `Locale.current` (it is always en_001), so there the preprocessor rewrites the calls in app code that
/// read it (`Locale.current`, `date.formatted(date:time:)`, `.formatted(.dateTime...)`, `DateFormatter()`) to the
/// members below.
public enum _RenderedLocale {
    nonisolated(unsafe) public static var current = Locale(identifier: "en_US")
}

extension Locale {
    public static var _rendered: Locale { _RenderedLocale.current }
}

extension Date {
    public func _renderedFormatted(date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> String {
        formatted(Date.FormatStyle(date: date, time: time, locale: _RenderedLocale.current, timeZone: .current))
    }
}

extension Date.FormatStyle {
    /// `.dateTime` in the render's locale.
    public static var _renderedDateTime: Date.FormatStyle { Date.FormatStyle(locale: _RenderedLocale.current, timeZone: .current) }
}

extension DateFormatter {
    /// `DateFormatter()` in the render's locale.
    public static func _rendered() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = _RenderedLocale.current
        return formatter
    }
}
