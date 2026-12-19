/// Where the input line's buttons go: beside its field while they leave it at least half the line, else on a row of
/// their own under it, so the field never shrinks to a few letters, at the largest text sizes or on a phone
public enum InputLineRow {
    /// Whether buttons `buttons` points wide, `spacing` points from the field, go beside it on a line `width` points wide
    public static func beside(width: Double, buttons: Double, spacing: Double) -> Bool {
        width - spacing - buttons >= width / 2
    }
}
