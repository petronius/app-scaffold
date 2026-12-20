import SwiftUI
import AppText

/// The title row of a tab's root screen: a large leading title with the
/// screen's buttons at the trailing end of the same row, pinned above the
/// scrolling content, and an optional control under it (a search field).
///
/// A custom row and not the system large navigation title: the system
/// draws a bar row for the buttons and then the title in a row of its own
/// under it, which leaves a band of empty space at the top of every tab.
/// This row draws the title and the buttons together at the top. The cost
/// is that the title does not shrink on scroll, which these screens do not
/// need.
///
/// Applied with `screenHeader(_:trailing:accessory:)`, which also hides
/// the system bar. Pushed screens keep their own navigation bar and back
/// button, and sheets keep theirs (spec/DESIGN-STYLE.md, Screen headers).
struct ScreenHeader<Trailing: View, Accessory: View>: View {
    let title: String
    let trailing: Trailing
    let accessory: Accessory
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The space between two buttons of the header, in points.
    private static var buttonSpacing: CGFloat { 10 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // At the accessibility sizes the title takes the row, and the
            // buttons sit in a row under it.
            if typeSize.isAccessibilitySize {
                heading
                HStack(spacing: Self.buttonSpacing) { trailing }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    heading
                    Spacer(minLength: 8)
                    HStack(spacing: Self.buttonSpacing) { trailing }
                }
            }
            accessory
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heading: some View {
        Text(title)
            .font(.largeTitle.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// Puts a `ScreenHeader` above this content on the grouped background
    /// and hides the system navigation bar. The navigation title stays set,
    /// so a pushed screen's back button still names the tab.
    func screenHeader<Trailing: View, Accessory: View>(_ title: String,
                                                       @ViewBuilder trailing: () -> Trailing,
                                                       @ViewBuilder accessory: () -> Accessory) -> some View {
        VStack(spacing: 0) {
            ScreenHeader(title: title, trailing: trailing(), accessory: accessory())
            // Full size, so content that does not fill the page (a loading
            // spinner) still leaves the header at the top.
            self.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(title)
        .toolbar(.hidden, for: .navigationBar)
    }

    /// A `ScreenHeader` with buttons and nothing under the title.
    func screenHeader<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        screenHeader(title, trailing: trailing) { EmptyView() }
    }

    /// A `ScreenHeader` with the title alone.
    func screenHeader(_ title: String) -> some View {
        screenHeader(title) { EmptyView() } accessory: { EmptyView() }
    }

    /// How a symbol button of a `ScreenHeader` is drawn: a 44 pt circle of
    /// material, as the system bar draws its own buttons. The circle does
    /// not grow with the text size, as the system's does not: the symbol
    /// stops at the largest size before the accessibility ones, and a long
    /// press shows it large.
    func headerButtonChrome() -> some View {
        self
            .font(.body.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: 44, height: 44)
            .background(.regularMaterial, in: Circle())
            .contentShape(Circle())
            .accessibilityShowsLargeContentViewer()
    }

    /// How a button of a `ScreenHeader` with a word on it is drawn: the
    /// same material in a capsule 44 pt high.
    func headerTextChrome() -> some View {
        self
            .font(.body.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(.regularMaterial, in: Capsule())
            .contentShape(Capsule())
    }
}

/// A search field drawn in the page, under a `ScreenHeader`, where the
/// system's `searchable` field would sit in the navigation bar the header
/// hides. It looks and behaves like the system's: a magnifying glass, the
/// prompt, a clear button while there is text, and Cancel while it has
/// focus, which empties it and closes the keyboard.
struct SearchField: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(prompt, text: $text)
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Copy.action.clearSearch)
                }
            }
            .padding(.leading, 8)
            // The 44 pt row is the hit region; the drawn field is the
            // system's 36 pt.
            .frame(minHeight: 44)
            .background {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(.tertiarySystemFill))
                    .frame(height: 36)
            }
            .contentShape(Rectangle())
            .onTapGesture { focused = true }

            if focused {
                Button(Copy.action.cancel) {
                    text = ""
                    focused = false
                }
            }
        }
    }
}
