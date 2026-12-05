import SwiftUI

/// The page every main tab sits on, as Learn does: a scroll view that runs under the status
/// bar so the hero reaches the top edge, with a bar backdrop that fades in once the hero has
/// scrolled away.
struct HeroPage<Hero: View, Content: View>: View {
    @ViewBuilder var hero: (_ topInset: CGFloat) -> Hero
    @ViewBuilder var content: Content
    @State private var scrolledPastHero = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let statusBar = proxy.safeAreaInsets.top
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    hero(statusBar)
                    content
                }
                .padding(.bottom, 110)
            }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 220 } action: { _, scrolled in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { scrolledPastHero = scrolled }
            }
            .ignoresSafeArea(edges: .top)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(.bar)
                    .frame(height: statusBar)
                    .ignoresSafeArea(edges: .top)
                    .opacity(scrolledPastHero ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .background(SL.page)
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// What sits behind a tab's hero.
enum HeroArt {
    /// A lesson still, turned monochrome and toned with `tint`.
    case still(String, tint: Color = HeroArt.olive)
    /// Two stills side by side, toned with the overlay's A and B colours.
    case pair(String, String)
    /// Learn's hero grade: a muted olive rather than the neon lime used for data.
    static let olive = Color(hex: "A9C46A")
}

/// The top of Overlay, Community and Videos, in the same language as Learn's hero: a toned,
/// full-bleed photograph, the brand and profile, a large headline and up to two actions.
struct TabHero<Actions: View, Accessory: View>: View {
    let eyebrow: String
    let title: String
    let subtitle: String
    let art: HeroArt
    var appState: AppStateViewModel?
    let topInset: CGFloat
    var height: CGFloat = 380
    @ViewBuilder var actions: Actions
    /// Sits top-right under the profile photo, like Learn's "Practise next" card.
    @ViewBuilder var accessory: Accessory
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                BrandMark(size: 20, onImage: true).padding(.top, 10)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 10) {
                    if let appState, appState.isLoggedIn == .loggedIn {
                        ProfileButton(user: appState.currentUser)
                    }
                    accessory
                }
            }
            Spacer(minLength: 40)
            Text(eyebrow)
                .font(.geistMono(.caption2))
                .tracking(1.4)
                .foregroundStyle(SL.lime)
            Text(title)
                .font(.geist(.largeTitle, weight: .medium))
                .tracking(-1.1)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.geist(.subheadline))
                .foregroundStyle(.white.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
            FlowRow(spacing: 10) { actions }
                .padding(.top, 6)
        }
        .padding(.horizontal, 18)
        .padding(.top, topInset + 8)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, minHeight: height + topInset, alignment: .topLeading)
        .background {
            ZStack {
                Color.black
                artwork
                LinearGradient(colors: [.black.opacity(colorScheme == .dark ? 0.5 : 0.35), .clear],
                               startPoint: .top, endPoint: .center)
                LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .center, endPoint: .bottom)
            }
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36))
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var artwork: some View {
        switch art {
        case .still(let name, let tint):
            toned(name, tint)
        case .pair(let first, let second):
            HStack(spacing: 2) {
                toned(first, Color(uiColor: SL.overlayFirst))
                toned(second, Color(uiColor: SL.overlaySecond))
            }
        }
    }

    /// Monochrome, then multiplied by the tint: the same grade as Learn's hero still.
    private func toned(_ name: String, _ tint: Color) -> some View {
        Color.clear.overlay {
            Image(name)
                .resizable()
                .scaledToFill()
                .grayscale(1)
                .contrast(1.15)
                .colorMultiply(tint)
                .brightness(-0.12)
        }
        .clipped()
    }
}

extension TabHero where Accessory == EmptyView {
    init(eyebrow: String, title: String, subtitle: String, art: HeroArt, appState: AppStateViewModel?,
         topInset: CGFloat, height: CGFloat = 380, @ViewBuilder actions: () -> Actions) {
        self.init(eyebrow: eyebrow, title: title, subtitle: subtitle, art: art, appState: appState,
                  topInset: topInset, height: height, actions: actions, accessory: { EmptyView() })
    }
}

// MARK: - Hero actions

/// The hero's main action: a white pill with the brand-coloured arrow disc, as on Learn.
struct HeroPrimaryButtonStyle: ButtonStyle {
    var symbol = "arrow.up.right"
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.label
                .font(.geist(.subheadline, weight: .semibold))
            Image(systemName: symbol)
                .font(.geist(.footnote, weight: .bold))
                .foregroundStyle(SL.onGreen)
                .scaledFrame(width: 32, relativeTo: .footnote)
                .background(SL.tint, in: Circle())
        }
        .foregroundStyle(Color.black)
        .padding(.leading, 18)
        .padding(.trailing, 7)
        .frame(minHeight: 46)
        .background(Color.white, in: Capsule())
        .opacity(isEnabled ? 1 : 0.55)
        .pressable(configuration.isPressed)
    }
}

/// The hero's second action: frosted glass.
struct HeroGlassButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.geist(.subheadline, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 46)
            .slGlass(radius: 23)
            .opacity(isEnabled ? 1 : 0.55)
            .pressable(configuration.isPressed)
    }
}

extension ButtonStyle where Self == HeroPrimaryButtonStyle {
    static var heroPrimary: HeroPrimaryButtonStyle { HeroPrimaryButtonStyle() }
}

extension ButtonStyle where Self == HeroGlassButtonStyle {
    static var heroGlass: HeroGlassButtonStyle { HeroGlassButtonStyle() }
}

// MARK: - Press feedback

/// A card that answers the finger: it settles to 97% while pressed and springs back.
struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.pressable(configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableCardStyle {
    static var pressableCard: PressableCardStyle { PressableCardStyle() }
}

private struct Pressable: ViewModifier {
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(isPressed && reduceMotion ? 0.8 : 1)
            // Quick on the way down so it feels heard; the release settles a touch slower.
            .animation(isPressed ? .easeOut(duration: 0.12) : .spring(duration: 0.3, bounce: 0.15), value: isPressed)
    }
}

extension View {
    func pressable(_ isPressed: Bool) -> some View { modifier(Pressable(isPressed: isPressed)) }
}

// MARK: - Sections

/// A section title on the page: Geist headline with an optional mono count and trailing action.
struct PageSectionHeader<Trailing: View>: View {
    let title: String
    var count: Int?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.geist(.title3, weight: .semibold))
                .tracking(-0.3)
                .foregroundStyle(SL.ink)
                .accessibilityAddTraits(.isHeader)
            if let count {
                Text("\(count)")
                    .font(.geistMono(.footnote))
                    .foregroundStyle(SL.muted)
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension PageSectionHeader where Trailing == EmptyView {
    init(title: String, count: Int? = nil) {
        self.init(title: title, count: count, trailing: { EmptyView() })
    }
}

/// The resting card used on every tab: off-white, a hairline, 20-point corners.
extension View {
    func pageCard(radius: CGFloat = 20) -> some View {
        background(SL.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(SL.cardBorder))
    }
}

/// A small capsule status: a dot and a label.
struct StatusChip: View {
    let text: String
    var tone: Tone = .neutral

    enum Tone { case ready, working, problem, neutral }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(dot).frame(width: 6, height: 6)
            Text(text).font(.geist(.caption, weight: .medium))
        }
        .foregroundStyle(text_)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(fill, in: Capsule())
    }

    private var dot: Color {
        switch tone {
        case .ready: SL.data
        case .working: SL.fair
        case .problem: SL.errorText
        case .neutral: SL.idleDot
        }
    }
    private var fill: Color {
        switch tone {
        case .ready: SL.tick
        case .working: SL.noticeFill
        case .problem: SL.errorFill
        case .neutral: SL.modeTrack
        }
    }
    private var text_: Color {
        switch tone {
        case .ready: SL.tickText
        case .working: SL.noticeText
        case .problem: SL.errorText
        case .neutral: SL.muted
        }
    }
}
