internal import CSkia

// Draws presented sheets, covers, alerts and confirmation dialogs above the root view.
// `Renderer` wraps the resolved root with `PresentationHostNode.wrap(_:_:)`.

enum SheetMetrics {
    /// Large detent: sheet top = top safe-area inset + this.
    static let largeTopOffset: CGFloat = 10
    static let cornerRadius: CGFloat = 10
    /// Pushed-back presenter behind a large sheet.
    static let presenterScale: CGFloat = 0.92
    /// Presenter top edge sits this far above the sheet's top edge.
    static let presenterGapAboveSheet: CGFloat = 10
    static let presenterCornerRadius: CGFloat = 10
    static let presenterDimLight: Double = 0.12
    static let presenterDimDark: Double = 0.25
    /// Dim behind a sheet at a smaller detent.
    static let partialDimLight: Double = 0.2
    static let partialDimDark: Double = 0.4
    static let grabberSize = CGSize(width: 36, height: 5)
    static let grabberTop: CGFloat = 5
    static let elevatedDarkBackground = SystemColor.secondaryBackground   // 1C1C1E
    /// iPad (regular width): a centred form sheet over a dimmed presenter.
    static let formSheetSize = CGSize(width: 540, height: 620)
    static let formSheetCornerRadius: CGFloat = 10

    /// Liquid Glass sheets (iOS 26+). Values marked (est.) are estimates kept here for calibration.
    struct Glass {
        /// Below the large detent the sheet floats: inset from the screen's sides and bottom.
        var floatingInset: CGFloat = 8              // measured: iOS 27.0 simulator
        /// The medium detent's card top sits this far above the middle of the screen. measured: iOS 27.0 simulator (403.7pt)
        var mediumDetentRaise: CGFloat = 22.33
        /// The floating sheet lays its content out at screen width and scales it down to the card, about the card's
        /// top-left corner: (width - 2 x inset) / width, 0.959 on iPhone 16. measured: iOS 27.0 simulator
        /// (text and buttons 24pt from the card's edge land 23pt from it; rows 56pt tall come out 53.7pt)
        var floatingContentScales = true
        /// Floating corners are concentric with the display corners, but never tighter than this.
        var floatingMinCornerRadius: CGFloat = 34   // (est.)
        /// Large detent (attached, opaque) and iPad form sheet.
        var largeCornerRadius: CGFloat = 38         // (est.)
        var formSheetCornerRadius: CGFloat = 38     // (est.)
        /// iOS 27: a large sheet's top is the top of the safe area, over a presenter that keeps its place and is dimmed
        /// as behind a smaller detent. measured: iOS 27.2 simulator, iPhone 17 (card at 62pt; presenter 255 -> 204)
        var largeCoversPresenter = true
        /// A large sheet over another: its top sits this far below the other's, which is dimmed by
        /// `stackedDimLight`/`stackedDimDark` (the page behind both keeps its one dim). measured: iOS 27.2 simulator
        /// (cards at 62 and 72pt; 242 -> 213 light, 28 -> 20 dark)
        var stackedOffset: CGFloat = 10
        var stackedDimLight: Double = 0.12
        var stackedDimDark: Double = 0.28
        /// On a large sheet's opaque card the grabber moves the colour under it by a constant: darker on a light card,
        /// lighter on a dark one, in either appearance. measured: iOS 27.2 simulator (x 171.3...230.7pt, y 68...72pt;
        /// 255,204,0 -> 197,146,0 and 28,28,30 -> 98,98,104)
        var largeGrabberSize = CGSize(width: 59.33, height: 4)
        var largeGrabberTop: CGFloat = 6
        var largeGrabberDarkens = RGBA(0.2275, 0.2275, 0.2275, 1)
        var largeGrabberLightens = RGBA(0.275, 0.275, 0.283, 1)
        /// Dark: the presenter behind a sheet below the large detent is dimmed more than before iOS 26 (light keeps 0.2).
        var partialDimDark: Double = 0.48                   // measured: iOS 27.0 simulator (presenter at 0.52 of its colour)
        /// The grabber (drag indicator), in screen points: wider, thinner and a little lower than before iOS 26.
        var grabberSize = CGSize(width: 57.67, height: 4)   // measured: iOS 27.0 simulator (x 167.7...225.3pt)
        var grabberTop: CGFloat = 5.67                      // measured: iOS 27.0 simulator (y 409.3...413.3pt, card at 403.7pt)
        /// Light: darkens the glass to about 73%. Dark: adds a constant (plus-lighter), 34 -> 103 and 91 -> 157.
        var grabberLight = RGBA(0, 0, 0, 0.27)              // measured: iOS 27.0 simulator
        var grabberDark = RGBA(0.26, 0.26, 0.26, 1)         // measured: iOS 27.0 simulator
        /// iOS 26 keeps a short, 5pt grabber: 34.33x5pt, 4.67pt below the card's top, darkening the light glass to
        /// 76% (236 -> 179) and lifting the dark one by 71 levels. measured: iOS 26.5 simulator (10_Agenda,
        /// x 179.3...213.7pt, y 408.3...413.3pt, card at 403.7pt)
        static let grabberSize26 = CGSize(width: 34.33, height: 5)
        static let grabberTop26: CGFloat = 4.67
        static let grabberLight26 = RGBA(0, 0, 0, 0.24)
        static let grabberDark26 = RGBA(0.28, 0.28, 0.28, 1)
        /// Lists and forms in a floating sheet: no background of their own, and cards that only veil the glass.
        /// measured: iOS 27.0 simulator (form over the sheet's glass: 230 -> 215.5 light, 32 -> 47 dark)
        var listCardLight = RGBA(0, 0, 0, 0.063)
        var listCardDark = RGBA(1, 1, 1, 0.067)
        /// iOS 26: the floating sheet's glass is more opaque than a bar's, so content stays legible. (est.)
        /// iOS 27 uses the regular system glass: it turns the dimmed presenter's 204 gray into 230 (light)
        /// and black into 32 (dark), as a bar's glass does. measured: iOS 27.0 simulator
        var tintLight = RGBA(1, 1, 1, 0.67)         // measured: iOS 26.5 simulator (10_Agenda: 236 over the dimmed list; GlassTabsAndSheets-2)
        var tintDark = RGBA(0.11, 0.11, 0.12, 0.72) // (est.)
        /// iOS 27 dark: the system glass with a deeper black tint, so colours behind it come through darker
        /// (black still turns into 32). measured: iOS 27.0 simulator (GlassTabsAndSheets cards under the sheet)
        var tint27Dark = RGBA(0, 0, 0, 0.18)
        /// iOS 27 dark: the sheet's response to the blurred backdrop (the tint above stays as the linear fallback):
        /// like a bar's, it keeps bright, colourful content close to its own brightness while lifting black to 32.
        /// measured: iOS 27.0 simulator (per-pixel fit of the plain sheet of GlassTabsAndSheets-2 and 10_Agenda-1)
        var response27Dark = GlassResponse(luma: (0.1259, 0.9342, -0.5285), chroma: (1.0663, -0.0893))

        /// Radius of a floating card: the display radius less the inset.
        func floatingCornerRadius() -> CGFloat {
            max(floatingMinCornerRadius, _currentConfiguration().device.cornerRadius - floatingInset)
        }
        func appearance(_ scheme: ColorScheme, design: DesignLanguage) -> GlassAppearance {
            var a = GlassAppearance.system(.regular, scheme: scheme, design: design)
            if design == .liquidGlass26 {
                a.tint = scheme == .dark ? tintDark : tintLight
            } else if scheme == .dark {
                a.tint = tint27Dark
                if design == .liquidGlass27 { a.response = response27Dark }
            }
            return a
        }
    }
    static func forDesign(_ design: DesignLanguage) -> Glass {
        var g = Glass()
        if design == .liquidGlass26 {
            g.grabberSize = Glass.grabberSize26
            g.grabberTop = Glass.grabberTop26
            g.grabberLight = Glass.grabberLight26
            g.grabberDark = Glass.grabberDark26
            g.largeCoversPresenter = false
        }
        return g
    }
}

enum AlertMetrics {
    static let width: CGFloat = 270
    static let cornerRadius: CGFloat = 14
    static let paddingTop: CGFloat = 19
    static let paddingSide: CGFloat = 16
    static let paddingBottom: CGFloat = 15
    static let titleMessageSpacing: CGFloat = 2
    static let titleFontSize: CGFloat = 17
    static let messageFontSize: CGFloat = 13
    static let actionHeight: CGFloat = 44
    static let actionFontSize: CGFloat = 17
    static let actionTextPadding: CGFloat = 8
    static let dimLight: Double = 0.2
    static let dimDark: Double = 0.48
    static let backgroundLight = RGBA(hex: 0xF2F2F2, alpha: 0.8)
    static let backgroundDark = RGBA(hex: 0x252525, alpha: 0.82)
    static let blurRadius: CGFloat = 30

    /// Liquid Glass alert (iOS 26+). Values marked (est.) are estimates kept here for calibration.
    struct Glass {
        var width: CGFloat = 320                    // measured: iOS 27.0 simulator (36.7...356.7pt)
        /// Concentric with the buttons: half their height plus their inset.
        var cornerRadius: CGFloat = 40              // (est.)
        /// Padding beside the title and message, and above the title.
        var textPadding: CGFloat = 30               // measured: iOS 27.0 simulator
        var textPaddingTop: CGFloat = 21.67         // measured: iOS 27.0 simulator
        var titleMessageSpacing: CGFloat = 7.67     // measured: iOS 27.0 simulator
        var titleFontSize: CGFloat = 17
        var messageFontSize: CGFloat = 15
        /// Space between the text and the buttons.
        var textToButtons: CGFloat = 20.33          // measured: iOS 27.0 simulator
        /// Buttons: inset from the card's sides and bottom.
        var buttonInset: CGFloat = 16               // measured: iOS 27.0 simulator
        var buttonBottomInset: CGFloat = 15.33      // measured: iOS 27.0 simulator
        var buttonHeight: CGFloat = 48              // measured: iOS 27.0 simulator
        var buttonGap: CGFloat = 8                  // measured: iOS 27.0 simulator
        /// Confirmation dialog on iPhone: the alert's card, this wide, undimmed and without its cancel button.
        /// measured: iOS 26.5 and 27.0 simulators (buttons 208pt, text 180pt, centred in the safe area)
        var dialogWidth: CGFloat = 240
        var buttonFontSize: CGFloat = 17
        var buttonTextPadding: CGFloat = 10
        var buttonFill = SystemColor.fill
        /// The button labels are medium weight. measured: iOS 27.0 and 26.5 simulators ("Cancel" 52pt wide in
        /// Presentations, as wide and as heavy on both)
        var buttonWeight = Font.Weight.medium
        /// iOS 27: the buttons darken (light) or lighten (dark) the card without greying it, and a destructive
        /// label is a deeper red in light mode and a light red in dark mode (iOS 26.5 keeps the system red).
        /// measured: iOS 27.0 simulator (GlassTabsAndSheets-3/4/5: card 234,219,160 -> button 206,191,145;
        /// dark 112,104,55 -> 140,134,87; destructive 224,36,42 and 255,137,140)
        var buttonFill27 = DynamicColor(0x000000, 0xFFFFFF, alpha: 0.12, darkAlpha: 0.2)
        var destructive27 = DynamicColor(0xE0242A, 0xFF8988)
        func buttonFill(_ design: DesignLanguage) -> DynamicColor { design == .liquidGlass27 ? buttonFill27 : buttonFill }
        var tintLight = RGBA(1, 1, 1, 0.7)          // (est.)
        var tintDark = RGBA(0.13, 0.13, 0.14, 0.7)  // (est.)
        /// iOS 27: the colours behind the card show through more. measured: iOS 27.0 simulator
        /// (least-squares fits of the cards of GlassTabsAndSheets-3/4/5: light 33% of the backdrop + 163
        /// levels, then saturation 2.46; dark 60% + 37 levels, then 2.0, which also keeps the card over
        /// the dimmed black of 11_Profile at 37)
        var tint27Light = RGBA(0.961, 0.961, 0.961, 0.667)
        var saturation27Light: Float = 2.46
        var tint27Dark = RGBA(0.04, 0.04, 0.04, 0.4)
        var saturation27Dark: Float = 2.0
        /// iOS 27: the card blurs what is behind it much more than a bar does (the black gaps between the
        /// cards of GlassTabsAndSheets-5 disappear under it). measured: iOS 27.0 simulator (best of 14...60pt
        /// over GlassTabsAndSheets-3/4/5 and 11_Profile, both schemes)
        var blurRadius27: CGFloat = 40
        /// iOS 27: the card's response to the blurred backdrop (the tint and saturation above stay as the linear
        /// fallback). Dark lifts the dimmed black to 30 but keeps bright, colourful cards close to their own
        /// brightness, which no single tint and saturation can do (GlassTabsAndSheets-5); light lifts towards
        /// white a little more than a bar. measured: iOS 27.0 simulator (per-pixel fit of the plain card of
        /// GlassTabsAndSheets-3/4/5 and 11_Profile-1; dark fit: luma 0.119 + 0.9318 l - 0.5603 l², colour
        /// 1.2016 - 0.5777 l). Dark is kept halfway to the linear model: the full fit brightened the rims and
        /// the misaligned button edges of GlassTabsAndSheets-4 enough to make it worse overall.
        var response27Light = GlassResponse(luma: (0.5648, 0.459, 0.0045), chroma: (0.9581, -0.1076))
        var response27Dark = GlassResponse(luma: (0.132, 0.766, -0.28), chroma: (1.2008, -0.289))

        func appearance(_ scheme: ColorScheme, design: DesignLanguage) -> GlassAppearance {
            var a = GlassAppearance.system(.regular, scheme: scheme, design: design)
            a.tint = scheme == .dark ? tintDark : tintLight
            if design == .liquidGlass27 {
                a.tint = scheme == .dark ? tint27Dark : tint27Light
                a.saturation = scheme == .dark ? saturation27Dark : saturation27Light
                a.blurRadius = blurRadius27
                a.response = scheme == .dark ? response27Dark : response27Light
            }
            return a
        }
    }
    static func forDesign(_ design: DesignLanguage) -> Glass { Glass() }
}

enum DialogMetrics {
    static let sideMargin: CGFloat = 8
    static let bottomMargin: CGFloat = 8
    static let cornerRadius: CGFloat = 13
    static let cancelGap: CGFloat = 8
    static let rowHeight: CGFloat = 57
    static let actionFontSize: CGFloat = 20
    static let headerFontSize: CGFloat = 13
    static let headerPaddingTop: CGFloat = 14
    static let headerPaddingBottom: CGFloat = 14
    static let headerPaddingSide: CGFloat = 16
    static let titleMessageSpacing: CGFloat = 2
    static let cancelBackground = DynamicColor(0xFFFFFF, 0x2C2C2E)

    /// Liquid Glass confirmation dialog (iOS 26+): one glass card at the bottom. (est.) throughout.
    struct Glass {
        /// Inset from the screen's sides and bottom, as a floating sheet.
        var inset: CGFloat = 8
        var headerFontSize: CGFloat = 13
        var headerPaddingTop: CGFloat = 18
        var headerPaddingBottom: CGFloat = 14
        var headerPaddingSide: CGFloat = 24
        var titleMessageSpacing: CGFloat = 3
        var rowHeight: CGFloat = 56
        var actionFontSize: CGFloat = 17
        /// Hairlines between rows are inset this far from the card's sides.
        var separatorInset: CGFloat = 20
        /// How far the last row may reach into the bottom safe area (the home indicator stays below its label).
        var homeIndicatorOverlap: CGFloat = 14
        var cornerRadius: CGFloat { SheetMetrics.forDesign(.liquidGlass26).floatingCornerRadius() }
    }
    static func forDesign(_ design: DesignLanguage) -> Glass { Glass() }
}

// MARK: - Host

final class PresentationHostNode: Node {
    let base: Node
    let layers: [PresentationLayerNode]
    private var containerLocal = CGRect.zero

    init(base: Node, layers: [PresentationLayerNode]) {
        self.base = base
        self.layers = layers
        super.init(children: [base] + layers)
        traits = base.traits
    }

    /// Wraps `root` when anything in it is presented; otherwise returns it unchanged.
    static func wrap(_ root: Node, _ ctx: ResolveContext) -> Node {
        let records = root.preferences[PresentationsKey.self]
        guard !records.isEmpty else { return root }
        var layers: [PresentationLayerNode] = []
        func add(_ record: PresentationRecord) {
            let layer = makeLayer(record)
            layers.append(layer)
            // A presentation's own presentations go above it.
            for nested in layer.nestedRecords { add(nested) }
        }
        for record in records { add(record) }
        return PresentationHostNode(base: root, layers: layers)
    }

    static func makeLayer(_ record: PresentationRecord) -> PresentationLayerNode {
        let layer = makeLayerNode(record)
        layer.dismiss = record.dismiss
        return layer
    }

    private static func makeLayerNode(_ record: PresentationRecord) -> PresentationLayerNode {
        if record.ctx.env.renderPlatform == .tvOS { return makeTVLayerNode(record) }
        switch record.style {
        case .sheet:
            let ctx = record.ctx.child("sheet").with { $0.isElevatedPresentation = true }
            return SheetLayerNode(content: resolveContent(record, ctx), env: ctx.env)
        case .fullScreenCover:
            let ctx = record.ctx.child("cover")
            return CoverLayerNode(content: resolveContent(record, ctx), env: ctx.env)
        case .alert(let spec):
            return DimmedCardLayerNode(card: AlertCardNode(spec: spec, ctx: record.ctx.child("alert")), env: record.ctx.env, atBottom: false)
        case .confirmationDialog(let spec):
            if record.ctx.env.designLanguage.isGlass, record.ctx.env.renderPlatform == .iOS,
               _currentConfiguration().device.idiom == .phone {
                return DimmedCardLayerNode(card: AlertCardNode(spec: spec, ctx: record.ctx.child("dialog"), dialog: true),
                                           env: record.ctx.env, atBottom: false)
            }
            return DimmedCardLayerNode(card: DialogCardNode(spec: spec, ctx: record.ctx.child("dialog")), env: record.ctx.env, atBottom: true)
        }
    }

    private static func resolveContent(_ record: PresentationRecord, _ ctx: ResolveContext) -> Node {
        let nodes = record.content?(ctx) ?? []
        if nodes.count == 1 { return nodes[0] }
        return StackNode(axis: .vertical, alignment: .center, spacing: nil, children: nodes)
    }

    override func measure(_ proposal: ProposedViewSize) -> CGSize { base.sizeThatFits(proposal) }

    override func layout(size: CGSize, _ ctx: PlaceContext) {
        base.place(at: .zero, size: size, ctx)
        containerLocal = ctx.container.offsetBy(dx: -ctx.origin.x, dy: -ctx.origin.y)
        let deviceInsets = EdgeInsets(top: ctx.safeRect.minY - ctx.container.minY, leading: ctx.safeRect.minX - ctx.container.minX,
                                      bottom: ctx.container.maxY - ctx.safeRect.maxY, trailing: ctx.container.maxX - ctx.safeRect.maxX)
        var largeSheets = 0
        for layer in layers {
            layer.deviceInsets = deviceInsets
            let sheet = layer as? SheetLayerNode
            sheet?.stackDepth = largeSheets
            layer.place(at: containerLocal.origin, size: containerLocal.size, ctx)
            largeSheets = sheet?.isLargeCard == true ? largeSheets + 1 : 0
        }
        // The status bar sits on black above a pushed-back presenter.
        if let top = layers.last(where: { !($0 is DimmedCardLayerNode) }) as? SheetLayerNode, case .pushBack = top.backdrop {
            preferences.set(StatusBarSchemeKey.self, .dark)
        }
    }

    override func drawContent(_ p: Painter) { drawLayer(layers.count - 1, p) }

    private func drawBelow(_ index: Int, _ p: Painter) {
        if index == 0 { base.draw(p) } else { drawLayer(index - 1, p) }
    }

    private func drawLayer(_ index: Int, _ p: Painter) {
        guard index >= 0 else { base.draw(p); return }
        let layer = layers[index]
        let rect = containerLocal
        switch layer.backdrop {
        case .none:
            break
        case .dim(let amount):
            drawBelow(index, p)
            if amount > 0 { p.fill(Path(rect), with: .color(RGBA(0, 0, 0, amount)), in: rect) }
        case .dimCard(let amount):
            drawBelow(index, p)
            if let below = index > 0 ? layers[index - 1] as? SheetLayerNode : nil {
                p.fill(below.cardShape, with: .color(RGBA(0, 0, 0, amount)), in: below.cardRect)
            }
        case .pushBack(let presenterTop, let dim):
            p.fill(Path(rect), with: .color(.black), in: rect)
            let s = SheetMetrics.presenterScale
            p.save()
            p.translate(rect.minX + rect.width * (1 - s) / 2, rect.minY + presenterTop)
            p.scale(s, s)
            p.translate(-rect.minX, -rect.minY)
            let clip = Path(roundedRect: rect, cornerRadius: SheetMetrics.presenterCornerRadius / s, style: .continuous)
            p.clip(clip)
            drawBelow(index, p)
            p.fill(Path(rect), with: .color(RGBA(0, 0, 0, dim)), in: rect)
            p.restore()
        }
        layer.draw(p)
    }
}

/// One presented thing, laid out over the full container.
class PresentationLayerNode: Node {
    enum Backdrop {
        case none
        case dim(Double)
        /// Only the sheet right under this one is dimmed.
        case dimCard(Double)
        /// The presenter is scaled back with its top at `presenterTop` (container coordinates).
        case pushBack(presenterTop: CGFloat, dim: Double)
    }
    var backdrop: Backdrop = .none
    var deviceInsets = EdgeInsets()
    /// Ends this presentation (remote Menu, alert buttons).
    var dismiss: (@MainActor () -> Void)?
    var nestedRecords: [PresentationRecord] { [] }
}

// MARK: - Sheet

final class SheetLayerNode: PresentationLayerNode {
    let content: Node
    let options: PresentationOptions
    let env: EnvironmentValues
    private(set) var cardRect = CGRect.zero
    private var showsGrabber = false
    private var isFormSheet = false
    /// Glass, below the large detent: a card inset from the screen edges with glass behind the content.
    private(set) var isFloating = false
    private var isLarge = false
    /// Glass floating sheets draw their content scaled by this about the card's top-left corner (1 otherwise).
    private(set) var contentScale: CGFloat = 1

    /// A rect in the content's layout coordinates (absolute) as it appears on screen.
    func contentToScreen(_ r: CGRect) -> CGRect {
        guard contentScale != 1 else { return r }
        let o = CGPoint(x: absoluteOrigin.x + cardRect.minX, y: absoluteOrigin.y + cardRect.minY)
        return CGRect(x: o.x + (r.minX - o.x) * contentScale, y: o.y + (r.minY - o.y) * contentScale,
                      width: r.width * contentScale, height: r.height * contentScale)
    }

    init(content: Node, env: EnvironmentValues) {
        self.content = content
        self.env = env
        self.options = content.preferences[PresentationOptionsKey.self]
        var kids: [Node] = []
        if let bg = options.backgroundNode { kids.append(bg) }
        kids.append(content)
        super.init(children: kids)
    }

    override var nestedRecords: [PresentationRecord] { content.preferences[PresentationsKey.self] }

    /// How many large sheets are under this one (iOS 27 stacks them).
    var stackDepth = 0
    private var coversPresenter: Bool {
        env.designLanguage.isGlass && SheetMetrics.forDesign(env.designLanguage).largeCoversPresenter
    }
    /// Whether the card, placed in a screen of this size, is at the large detent. `layout` decides it again.
    private(set) var isLargeCard = false

    private var largeTop: CGFloat {
        guard coversPresenter else { return deviceInsets.top + SheetMetrics.largeTopOffset }
        return deviceInsets.top + CGFloat(stackDepth) * SheetMetrics.forDesign(env.designLanguage).stackedOffset
    }

    private func top(for detent: PresentationDetent, size: CGSize) -> CGFloat {
        let maxHeight = size.height - largeTop - deviceInsets.bottom
        let top: CGFloat
        switch detent.kind {
        case .large: top = largeTop
        case .medium: top = size.height / 2 - (env.designLanguage.isGlass ? SheetMetrics.forDesign(env.designLanguage).mediumDetentRaise : 0)
        case .fraction(let f): top = size.height - f * (size.height - largeTop)
        case .height(let h): top = size.height - deviceInsets.bottom - h
        case .custom:
            let context = PresentationDetent.Context(maxDetentValue: maxHeight, environment: env)
            let h = detent.customHeight?(context) ?? maxHeight
            top = size.height - deviceInsets.bottom - h
        }
        return min(max(top, largeTop), size.height)
    }

    override func layout(size: CGSize, _ ctx: PlaceContext) {
        isFormSheet = _currentConfiguration().device.idiom == .pad && env.horizontalSizeClass == .regular
        if isFormSheet { layoutFormSheet(size: size, ctx); return }
        let detents = options.detents ?? [.large]
        let tops = detents.map { top(for: $0, size: size) }
        var cardTop = tops.max() ?? largeTop  // the smallest detent
        if let selection = options.selection, detents.contains(selection) { cardTop = top(for: selection, size: size) }
        let isLarge = cardTop <= largeTop + 0.5
        self.isLarge = isLarge
        isLargeCard = isLarge
        showsGrabber = options.dragIndicator == .visible || (options.dragIndicator != .hidden && detents.count > 1)

        let dark = env.colorScheme == .dark
        if isLarge, coversPresenter {
            let glass = SheetMetrics.forDesign(env.designLanguage)
            backdrop = stackDepth > 0 ? .dimCard(dark ? glass.stackedDimDark : glass.stackedDimLight)
                : .dim(dark ? glass.partialDimDark : SheetMetrics.partialDimLight)
        } else if isLarge {
            backdrop = .pushBack(presenterTop: cardTop - SheetMetrics.presenterGapAboveSheet,
                                 dim: dark ? SheetMetrics.presenterDimDark : SheetMetrics.presenterDimLight)
        } else {
            var interactive = false
            if case .enabled(let upThrough)? = options.backgroundInteraction?.kind {
                interactive = upThrough.map { cardTop >= top(for: $0, size: size) - 0.5 } ?? true
            }
            let dimDark = env.designLanguage.isGlass ? SheetMetrics.forDesign(env.designLanguage).partialDimDark : SheetMetrics.partialDimDark
            backdrop = .dim(interactive ? 0 : (dark ? dimDark : SheetMetrics.partialDimLight))
        }

        isFloating = env.designLanguage.isGlass && !isLarge
        var safeInsets = EdgeInsets(top: 0, leading: deviceInsets.leading, bottom: deviceInsets.bottom, trailing: deviceInsets.trailing)
        if isFloating {
            let inset = SheetMetrics.forDesign(env.designLanguage).floatingInset
            cardRect = CGRect(x: inset, y: cardTop, width: size.width - inset * 2, height: max(0, size.height - inset - cardTop))
            // The device's insets, measured from the card's edges instead of the screen's.
            safeInsets = EdgeInsets(top: 0, leading: max(0, deviceInsets.leading - inset), bottom: max(0, deviceInsets.bottom - inset),
                                    trailing: max(0, deviceInsets.trailing - inset))
        } else {
            cardRect = CGRect(x: 0, y: cardTop, width: size.width, height: size.height - cardTop)
        }
        contentScale = 1
        if isFloating, SheetMetrics.forDesign(env.designLanguage).floatingContentScales, size.width > 0 {
            contentScale = cardRect.width / size.width
        }
        // The rect the content is laid out in: the card, or for a scaled sheet the card before scaling
        // (same top-left corner); `drawContent` scales it down onto the card.
        let layoutRect = CGRect(origin: cardRect.origin, size: CGSize(width: cardRect.width / contentScale,
                                                                      height: cardRect.height / contentScale))
        if contentScale != 1 {
            safeInsets = EdgeInsets(top: 0, leading: safeInsets.leading / contentScale, bottom: safeInsets.bottom / contentScale,
                                    trailing: safeInsets.trailing / contentScale)
        }
        let absCard = layoutRect.offsetBy(dx: ctx.origin.x, dy: ctx.origin.y)
        var inner = ctx
        inner.container = absCard
        inner.safeRect = absCard.inset(by: safeInsets)
        options.backgroundNode?.place(at: layoutRect.origin, size: layoutRect.size, inner)
        let safeLocal = inner.safeRect.offsetBy(dx: -ctx.origin.x, dy: -ctx.origin.y)
        let c = content.sizeThatFits(ProposedViewSize(safeLocal.size))
        content.place(at: CGPoint(x: safeLocal.midX - c.width / 2, y: safeLocal.midY - c.height / 2), size: c, inner)
        if isFloating && options.backgroundNode == nil && options.backgroundPaint == nil { Self.markListsOnGlass(content) }
    }

    /// Lists shown directly on the floating sheet's glass (not inside a nested presentation, which is a layer of its own).
    private static func markListsOnGlass(_ node: Node) {
        if let list = node as? ListNode { list.onFloatingSheetGlass = true }
        for child in node.children { markListsOnGlass(child) }
    }

    /// iPad: a form sheet, 540x620 centred, never taller than the screen minus the status bar; detents do not apply.
    private func layoutFormSheet(size: CGSize, _ ctx: PlaceContext) {
        showsGrabber = false
        backdrop = .dim(env.colorScheme == .dark ? SheetMetrics.partialDimDark : SheetMetrics.partialDimLight)
        let fit = CGSize(width: min(SheetMetrics.formSheetSize.width, size.width - 40),
                         height: min(SheetMetrics.formSheetSize.height, size.height - deviceInsets.top - deviceInsets.bottom - 40))
        cardRect = CGRect(x: (size.width - fit.width) / 2, y: (size.height - fit.height) / 2, width: fit.width, height: fit.height)
        let absCard = cardRect.offsetBy(dx: ctx.origin.x, dy: ctx.origin.y)
        var inner = ctx
        inner.container = absCard
        inner.safeRect = absCard
        options.backgroundNode?.place(at: cardRect.origin, size: cardRect.size, inner)
        let c = content.sizeThatFits(ProposedViewSize(cardRect.size))
        content.place(at: CGPoint(x: cardRect.midX - c.width / 2, y: cardRect.midY - c.height / 2), size: c, inner)
    }

    private var cardRadius: CGFloat {
        let design = env.designLanguage
        let glass = SheetMetrics.forDesign(design)
        let defaultRadius: CGFloat
        if !design.isGlass {
            defaultRadius = isFormSheet ? SheetMetrics.formSheetCornerRadius : SheetMetrics.cornerRadius
        } else if isFormSheet {
            defaultRadius = glass.formSheetCornerRadius
        } else {
            defaultRadius = isFloating ? glass.floatingCornerRadius() : glass.largeCornerRadius
        }
        return options.cornerRadius ?? defaultRadius
    }

    var cardShape: Path {
        let radius = cardRadius
        return isFormSheet || isFloating ? Path(roundedRect: cardRect, cornerRadius: radius, style: .continuous)
            : Path(roundedRect: cardRect, cornerRadii: RectangleCornerRadii(topLeading: radius, topTrailing: radius), style: .continuous)
    }

    /// Whether the card is light, which decides the way the grabber stands out from it.
    private var cardIsLight: Bool {
        guard let paint = options.backgroundPaint, case .color(let c) = paint.kind else { return env.colorScheme == .light }
        return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b > 0.5
    }

    override func drawContent(_ p: Painter) {
        let design = env.designLanguage
        let glass = SheetMetrics.forDesign(design)
        let radius = cardRadius
        let shape = cardShape
        let glassBackground = isFloating && options.backgroundNode == nil && options.backgroundPaint == nil
        if glassBackground {
            // The dimmed presenter has been drawn: the glass refracts it.
            p.fillGlass(.roundedRect(cardRect, radius: min(radius, min(cardRect.width, cardRect.height) / 2)),
                        appearance: glass.appearance(env.colorScheme, design: design))
        }
        p.save()
        p.clip(shape)
        if options.backgroundNode == nil && !glassBackground {
            let paint = options.backgroundPaint ?? .color(env.colorScheme == .dark
                ? SheetMetrics.elevatedDarkBackground.resolve(.dark) : SystemColor.background.resolve(.light))
            p.fill(shape, with: paint, in: cardRect)
        }
        if contentScale != 1 {
            p.translate(cardRect.minX, cardRect.minY)
            p.scale(contentScale, contentScale)
            p.translate(-cardRect.minX, -cardRect.minY)
        }
        options.backgroundNode?.draw(p)
        content.draw(p)
        p.restore()
        if showsGrabber && isLarge && design.isGlass && glass.largeCoversPresenter && !isFormSheet {
            let g = glass.largeGrabberSize
            let r = CGRect(x: cardRect.midX - g.width / 2, y: cardRect.minY + glass.largeGrabberTop, width: g.width, height: g.height)
            let path = Path(roundedRect: r, cornerRadius: g.height / 2, style: .circular)
            if cardIsLight {
                // Subtracts: the colours are inverted, lightened and inverted back.
                p.saveLayer(.init(blendMode: .difference, bounds: r)); p.fill(path, with: .color(.white), in: r); p.restore()
                p.saveLayer(.init(blendMode: .plusLighter, bounds: r)); p.fill(path, with: .color(glass.largeGrabberDarkens), in: r); p.restore()
                p.saveLayer(.init(blendMode: .difference, bounds: r)); p.fill(path, with: .color(.white), in: r); p.restore()
            } else {
                p.saveLayer(.init(blendMode: .plusLighter, bounds: r))
                p.fill(path, with: .color(glass.largeGrabberLightens), in: r)
                p.restore()
            }
        } else if showsGrabber && design.isGlass && !isFormSheet {
            let g = glass.grabberSize
            let r = CGRect(x: cardRect.midX - g.width / 2, y: cardRect.minY + glass.grabberTop, width: g.width, height: g.height)
            let path = Path(roundedRect: r, cornerRadius: g.height / 2, style: .circular)
            if env.colorScheme == .dark {
                // Lightens what is under it by a constant amount, whatever the glass shows.
                p.saveLayer(.init(blendMode: .plusLighter, bounds: r))
                p.fill(path, with: .color(glass.grabberDark), in: r)
                p.restore()
            } else {
                p.fill(path, with: .color(glass.grabberLight), in: r)
            }
        } else if showsGrabber {
            let g = SheetMetrics.grabberSize
            let r = CGRect(x: cardRect.midX - g.width / 2, y: cardRect.minY + SheetMetrics.grabberTop, width: g.width, height: g.height)
            p.fill(Path(roundedRect: r, cornerRadius: g.height / 2, style: .circular),
                   with: .color(SystemColor.tertiaryLabel.resolve(env.colorScheme)), in: r)
        }
    }
}

// MARK: - Full-screen cover

final class CoverLayerNode: PresentationLayerNode {
    let content: Node
    let background: RGBA
    /// tvOS `.sheet`: drawn over a blurred, dimmed copy of the presenter instead of an opaque background.
    var tvSheet = false
    /// tvOS 26 `.sheet`: a glass card fitted to the content over the presenter dimmed by 20% (measured).
    var tvGlassSheet = false
    private let scheme: ColorScheme
    private let design: DesignLanguage
    init(content: Node, env: EnvironmentValues) {
        self.content = content
        scheme = env.colorScheme
        design = env.designLanguage
        background = SystemColor.background.resolve(env.colorScheme)
        super.init(children: [content])
        backdrop = .none
    }
    override var nestedRecords: [PresentationRecord] { content.preferences[PresentationsKey.self] }
    override func layout(size: CGSize, _ ctx: PlaceContext) {
        let safe = CGRect(origin: .zero, size: size).inset(by: deviceInsets)
        var inner = ctx
        inner.container = CGRect(origin: ctx.origin, size: size)
        inner.safeRect = safe.offsetBy(dx: ctx.origin.x, dy: ctx.origin.y)
        let c = content.sizeThatFits(ProposedViewSize(safe.size))
        content.place(at: CGPoint(x: safe.midX - c.width / 2, y: safe.midY - c.height / 2), size: c, inner)
    }
    override func drawContent(_ p: Painter) {
        let rect = CGRect(origin: .zero, size: frame.size)
        if tvGlassSheet {
            p.fill(Path(rect), with: .color(RGBA(0, 0, 0, TVMetrics.glassSheetDim(scheme))), in: rect)
            let card = content.frame.insetBy(dx: 0, dy: -TVMetrics.glassSheetVerticalPadding)
            p.fillGlass(.roundedRect(card, radius: TVMetrics.glassAlertCornerRadius), appearance: TVColors.glassCard(scheme, design: design))
        } else if tvSheet {
            drawPresentationMaterial(p, Path(rect), tint: background.opacity(0.72))
        } else {
            p.fill(Path(rect), with: .color(background), in: rect)
        }
        content.draw(p)
    }
}

// MARK: - Alert and confirmation dialog

/// Dims what is below and shows a card centred (alert) or at the bottom (dialog).
final class DimmedCardLayerNode: PresentationLayerNode {
    let card: Node
    let atBottom: Bool
    init(card: Node, env: EnvironmentValues, atBottom: Bool) {
        self.card = card
        self.atBottom = atBottom
        super.init(children: [card])
        // The iOS 27 dialog card does not dim the screen. measured: iOS 27.0 simulator
        let undimmed = (card as? AlertCardNode)?.isDialog == true
        backdrop = .dim(undimmed ? 0 : env.colorScheme == .dark ? AlertMetrics.dimDark : AlertMetrics.dimLight)
    }
    override func layout(size: CGSize, _ ctx: PlaceContext) {
        if card is TVAlertCardNode { card.place(at: .zero, size: size, ctx); return }
        if let alert = card as? AlertCardNode, alert.design.isGlass {
            // Glass alerts (and the iOS 27 dialog card) are centred in the safe area.
            // measured: iOS 27.0 simulator (card centres at 438pt between 59 and 818pt)
            let c = card.sizeThatFits(ProposedViewSize(width: nil, height: nil))
            let top = deviceInsets.top, bottom = size.height - deviceInsets.bottom
            card.place(at: CGPoint(x: (size.width - c.width) / 2, y: (top + bottom - c.height) / 2), size: c, ctx)
            return
        }
        if atBottom, let dialog = card as? DialogCardNode, dialog.design.isGlass {
            // Glass: inset from the screen edges like a floating sheet.
            let inset = DialogMetrics.forDesign(dialog.design).inset
            let left = max(inset, deviceInsets.leading), right = max(inset, deviceInsets.trailing)
            dialog.bottomPadding = max(0, deviceInsets.bottom - inset - DialogMetrics.forDesign(dialog.design).homeIndicatorOverlap)
            let c = card.sizeThatFits(ProposedViewSize(width: size.width - left - right, height: nil))
            card.place(at: CGPoint(x: left, y: size.height - inset - c.height), size: c, ctx)
            return
        }
        let width = atBottom ? size.width - deviceInsets.leading - deviceInsets.trailing - DialogMetrics.sideMargin * 2 : AlertMetrics.width
        let c = card.sizeThatFits(ProposedViewSize(width: width, height: nil))
        let x = atBottom ? deviceInsets.leading + DialogMetrics.sideMargin : (size.width - c.width) / 2
        let y = atBottom ? size.height - deviceInsets.bottom - DialogMetrics.bottomMargin - c.height : (size.height - c.height) / 2
        card.place(at: CGPoint(x: x, y: y), size: c, ctx)
    }
}

/// Fills `path` with a blurred, saturated copy of what is behind it plus a tint.
@MainActor
func drawPresentationMaterial(_ p: Painter, _ path: Path, tint: RGBA) {
    p.save()
    p.clip(path)
    let sigma = Float(AlertMetrics.blurRadius / 2 * p.scale)
    let blur = sk_imagefilter_new_blur(sigma, sigma, CLAMP_SK_SHADER_TILEMODE, nil, nil)
    let saturate = sk_colorfilter_new_color_matrix(Painter.saturationMatrix(1.8))
    let backdrop = sk_imagefilter_new_color_filter(saturate, blur, nil)
    sk_colorfilter_unref(saturate)
    sk_imagefilter_unref(blur)
    p.saveLayer(Painter.LayerOptions(backdropFilter: backdrop, bounds: path.boundingRect))
    let bounds = path.boundingRect
    p.fill(Path(bounds), with: .color(tint), in: bounds)
    p.restore()
    p.restore()
}

/// Turns a dialog's actions into titles + roles.
@MainActor
func presentationActions(_ spec: DialogSpec, _ ctx: ResolveContext) -> [PresentationAction] {
    if let fixed = spec.fixedActions { return fixed }
    guard let resolver = spec.actions else { return [] }
    func role(_ node: Node) -> PresentationActionRole? {
        if let r = node.traits[PresentationActionRoleTraitKey.self] { return r }
        for child in node.children { if let r = role(child) { return r } }
        return nil
    }
    return resolver(ctx.child("actions")).compactMap { node in
        guard let text = node.firstDescendant(TextNode.self) else { return nil }
        @MainActor func activation(_ node: Node) -> (@MainActor () -> Void)? {
            if let a = node.ax?.info.activate { return a }
            for child in node.children { if let a = activation(child) { return a } }
            return nil
        }
        return PresentationAction(title: text.runs.map(\.text).joined(), role: role(node), activate: activation(node))
    }
}

@MainActor
private func textNode(_ string: String, size: CGFloat, weight: Font.Weight, color: RGBA, env: EnvironmentValues) -> TextNode {
    var e = env
    e.multilineTextAlignment = .center
    e.textCase = nil
    return Text(verbatim: string).font(.system(size: size, weight: weight)).foregroundColor(Color(color)).makeNode(e)
}

@MainActor
private func resolveDialogText(_ resolver: NodeResolver?, _ ctx: ResolveContext, size: CGFloat, weight: Font.Weight, color: RGBA,
                               alignment: TextAlignment = .center, spacing: CGFloat = AlertMetrics.titleMessageSpacing,
                               font: Font? = nil) -> Node? {
    guard let resolver else { return nil }
    let nodes = resolver(ctx.with {
        $0.font = font ?? .system(size: size, weight: weight)
        $0.multilineTextAlignment = alignment
        $0.foregroundStyle = AnyShapeStyle(Color(color))
        $0.foregroundStyleLevels = nil
        $0.textCase = nil
        $0.stackAxis = nil
    })
    if nodes.isEmpty { return nil }
    let stackAlignment: HorizontalAlignment = alignment == .leading ? .leading : .center
    return nodes.count == 1 ? nodes[0] : StackNode(axis: .vertical, alignment: stackAlignment.key, spacing: spacing, children: nodes)
}

final class AlertCardNode: Node {
    let title: Node?
    let message: Node?
    let actions: [TextNode]
    /// Each action's closure, in the order of `actions` (remote `select`).
    let actionHandlers: [(@MainActor () -> Void)?]
    let separatorColor: RGBA
    let background: RGBA
    let design: DesignLanguage
    private let scheme: ColorScheme
    private var horizontalActions = false
    private var hairlines: [CGRect] = []
    /// The cancel action is stored last (its place when stacked).
    private var cancelIsLast = false
    /// Glass only: each action's capsule (local coordinates, same order as `actions`). Nil for the flat alert.
    private(set) var glassActionCells: [CGRect]?
    /// iOS 27: a confirmation dialog drawn as a narrower alert card without its cancel action.
    let isDialog: Bool

    init(spec: DialogSpec, ctx: ResolveContext, dialog: Bool = false) {
        let env = ctx.env
        let scheme = env.colorScheme
        self.scheme = scheme
        let design = env.designLanguage
        self.design = design
        isDialog = dialog
        let label = SystemColor.label.resolve(scheme)
        if design.isGlass {
            let g = AlertMetrics.forDesign(design)
            title = spec.title.map { t in
                resolveDialogText(nodeResolver(t), ctx.child("title"), size: g.titleFontSize, weight: .semibold, color: label, alignment: .leading)
            } ?? nil
            // The message is set in the subheadline style, wrapped lines 20pt apart. measured: iOS 27.0 and 26.5
            // simulators (two-line messages 38pt tall in GlassTabsAndSheets-3/4, 11_Profile; lines at 405.7 and 425.7pt in both)
            message = resolveDialogText(spec.message, ctx.child("message"), size: g.messageFontSize, weight: .regular,
                                        color: SystemColor.secondaryLabel.resolve(scheme), alignment: .leading,
                                        font: .subheadline)
        } else {
            title = spec.title.map { t in
                resolveDialogText(nodeResolver(t), ctx.child("title"), size: AlertMetrics.titleFontSize, weight: .semibold, color: label)
            } ?? nil
            message = resolveDialogText(spec.message, ctx.child("message"), size: AlertMetrics.messageFontSize, weight: .regular, color: label)
        }
        var list = presentationActions(spec, ctx)
        if dialog { list.removeAll { $0.role == .cancel } }
        if list.isEmpty { list = [PresentationAction(title: "OK", role: nil)] }
        // UIKit puts the cancel action leftmost when side by side, last when stacked.
        if let cancel = list.firstIndex(where: { $0.role == .cancel }) {
            list.append(list.remove(at: cancel))
            cancelIsLast = true
        }
        let accent = Color.accentColor.rgba(in: env)
        let fontSize = design.isGlass ? AlertMetrics.forDesign(design).buttonFontSize : AlertMetrics.actionFontSize
        actionHandlers = list.map(\.activate)
        actions = list.map { action in
            if design.isGlass {
                // Label-coloured, medium weight; destructive red. measured: iOS 26.5 and 27.0 simulators
                let g = AlertMetrics.forDesign(design), refined = design == .liquidGlass27
                let red = (refined ? g.destructive27 : SystemColor.red).resolve(scheme)
                return textNode(action.title, size: fontSize, weight: g.buttonWeight,
                                color: action.role == .destructive ? red : label, env: env)
            }
            return textNode(action.title, size: fontSize, weight: action.role == .cancel ? .semibold : .regular,
                            color: action.role == .destructive ? SystemColor.red.resolve(scheme) : accent, env: env)
        }
        separatorColor = SystemColor.separator.resolve(scheme)
        background = scheme == .dark ? AlertMetrics.backgroundDark : AlertMetrics.backgroundLight
        super.init(children: [title, message].compactMap { $0 } + actions)
    }

    private var width: CGFloat {
        guard design.isGlass else { return AlertMetrics.width }
        return isDialog ? AlertMetrics.forDesign(design).dialogWidth : AlertMetrics.forDesign(design).width
    }
    private var textWidth: CGFloat {
        design.isGlass ? width - AlertMetrics.forDesign(design).textPadding * 2 : AlertMetrics.width - AlertMetrics.paddingSide * 2
    }

    private func textHeight() -> CGFloat {
        let spacing = design.isGlass ? AlertMetrics.forDesign(design).titleMessageSpacing : AlertMetrics.titleMessageSpacing
        var h: CGFloat = 0
        if let title { h += title.sizeThatFits(ProposedViewSize(width: textWidth, height: nil)).height }
        if let message {
            if title != nil { h += spacing }
            h += message.sizeThatFits(ProposedViewSize(width: textWidth, height: nil)).height
        }
        return h
    }

    private func headerHeight() -> CGFloat {
        if design.isGlass {
            let g = AlertMetrics.forDesign(design)
            return g.textPaddingTop + textHeight() + g.textToButtons
        }
        return AlertMetrics.paddingTop + AlertMetrics.paddingBottom + textHeight()
    }

    private func fitsSideBySide() -> Bool {
        guard actions.count == 2 else { return false }
        let half: CGFloat
        if design.isGlass {
            let g = AlertMetrics.forDesign(design)
            half = (width - g.buttonInset * 2 - g.buttonGap) / 2 - g.buttonTextPadding * 2
        } else {
            half = AlertMetrics.width / 2 - AlertMetrics.actionTextPadding * 2
        }
        return actions.allSatisfy { $0.sizeThatFits(.unspecified).width <= half }
    }

    override func measure(_ proposal: ProposedViewSize) -> CGSize {
        let rows = CGFloat(fitsSideBySide() ? 1 : actions.count)
        if design.isGlass {
            let g = AlertMetrics.forDesign(design)
            return CGSize(width: width, height: headerHeight() + rows * g.buttonHeight + (rows - 1) * g.buttonGap + g.buttonBottomInset)
        }
        return CGSize(width: AlertMetrics.width, height: headerHeight() + rows * AlertMetrics.actionHeight)
    }

    override func layout(size: CGSize, _ ctx: PlaceContext) {
        if design.isGlass { layoutGlass(size: size, ctx); return }
        var y = AlertMetrics.paddingTop
        if let title {
            let s = title.sizeThatFits(ProposedViewSize(width: textWidth, height: nil))
            title.place(at: CGPoint(x: (size.width - s.width) / 2, y: y), size: s, ctx)
            y += s.height
        }
        if let message {
            if title != nil { y += AlertMetrics.titleMessageSpacing }
            let s = message.sizeThatFits(ProposedViewSize(width: textWidth, height: nil))
            message.place(at: CGPoint(x: (size.width - s.width) / 2, y: y), size: s, ctx)
            y += s.height
        }
        y += AlertMetrics.paddingBottom
        let t = ChromeMetrics.hairline
        hairlines = [CGRect(x: 0, y: y, width: size.width, height: t)]
        horizontalActions = fitsSideBySide()
        let h = AlertMetrics.actionHeight
        for (i, action) in actions.enumerated() {
            let cell: CGRect
            if horizontalActions {
                // Side by side, UIKit puts the cancel action on the leading side.
                let column = cancelIsLast ? 1 - i : i
                cell = CGRect(x: CGFloat(column) * size.width / 2, y: y, width: size.width / 2, height: h)
                if i == 1 { hairlines.append(CGRect(x: size.width / 2 - t / 2, y: y, width: t, height: h)) }
            } else {
                cell = CGRect(x: 0, y: y + CGFloat(i) * h, width: size.width, height: h)
                if i > 0 { hairlines.append(CGRect(x: 0, y: cell.minY, width: size.width, height: t)) }
            }
            let maxWidth = cell.width - AlertMetrics.actionTextPadding * 2
            let s = action.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            action.place(at: CGPoint(x: cell.midX - s.width / 2, y: cell.midY - s.height / 2), size: s, ctx)
        }
    }

    /// Glass: leading-aligned text, then capsule buttons side by side (two) or stacked.
    private func layoutGlass(size: CGSize, _ ctx: PlaceContext) {
        let g = AlertMetrics.forDesign(design)
        var y = g.textPaddingTop
        if let title {
            let s = title.sizeThatFits(ProposedViewSize(width: textWidth, height: nil))
            title.place(at: CGPoint(x: g.textPadding, y: y), size: s, ctx)
            y += s.height
        }
        if let message {
            if title != nil { y += g.titleMessageSpacing }
            let s = message.sizeThatFits(ProposedViewSize(width: textWidth, height: nil))
            message.place(at: CGPoint(x: g.textPadding, y: y), size: s, ctx)
            y += s.height
        }
        y = headerHeight()
        horizontalActions = fitsSideBySide()
        let inner = size.width - g.buttonInset * 2
        var cells: [CGRect] = []
        for (i, action) in actions.enumerated() {
            let cell: CGRect
            if horizontalActions {
                let column = cancelIsLast ? 1 - i : i
                let w = (inner - g.buttonGap) / 2
                cell = CGRect(x: g.buttonInset + CGFloat(column) * (w + g.buttonGap), y: y, width: w, height: g.buttonHeight)
            } else {
                cell = CGRect(x: g.buttonInset, y: y + CGFloat(i) * (g.buttonHeight + g.buttonGap), width: inner, height: g.buttonHeight)
            }
            cells.append(cell)
            let s = action.sizeThatFits(ProposedViewSize(width: cell.width - g.buttonTextPadding * 2, height: nil))
            action.place(at: CGPoint(x: cell.midX - s.width / 2, y: cell.midY - s.height / 2), size: s, ctx)
        }
        glassActionCells = cells
    }

    override func drawContent(_ p: Painter) {
        let bounds = CGRect(origin: .zero, size: frame.size)
        if design.isGlass, let cells = glassActionCells {
            let g = AlertMetrics.forDesign(design)
            p.fillGlass(.roundedRect(bounds, radius: g.cornerRadius), appearance: g.appearance(scheme, design: design))
            let fill = _Paint.color(g.buttonFill(design).resolve(scheme))
            for cell in cells { p.fill(Path(roundedRect: cell, cornerRadius: cell.height / 2, style: .circular), with: fill, in: cell) }
            drawChildren(p)
            return
        }
        drawPresentationMaterial(p, Path(roundedRect: bounds, cornerRadius: AlertMetrics.cornerRadius, style: .continuous), tint: background)
        for line in hairlines { p.fill(Path(line), with: .color(separatorColor), in: line) }
        drawChildren(p)
    }
}

final class DialogCardNode: Node {
    let title: Node?
    let message: Node?
    let actions: [TextNode]
    let cancel: TextNode
    /// Each action's closure, in the order `actions + [cancel]` (remote `select`).
    let actionHandlers: [(@MainActor () -> Void)?]
    let separatorColor: RGBA
    let background: RGBA
    let cancelBackground: RGBA
    let design: DesignLanguage
    private let scheme: ColorScheme
    private var groupRect = CGRect.zero
    private var cancelRect = CGRect.zero
    private var hairlines: [CGRect] = []
    /// Glass only: room kept below the last row so it clears the home indicator.
    var bottomPadding: CGFloat = 0
    /// Glass only: each row (local coordinates), in the order `actions + [cancel]`. Nil for the flat dialog.
    private(set) var glassActionCells: [CGRect]?

    init(spec: DialogSpec, ctx: ResolveContext) {
        let env = ctx.env
        let scheme = env.colorScheme
        self.scheme = scheme
        let design = env.designLanguage
        self.design = design
        let glass = DialogMetrics.forDesign(design)
        let secondary = SystemColor.secondaryLabel.resolve(scheme)
        let headerSize = design.isGlass ? glass.headerFontSize : DialogMetrics.headerFontSize
        let actionSize = design.isGlass ? glass.actionFontSize : DialogMetrics.actionFontSize
        title = spec.title.map { t in
            resolveDialogText(nodeResolver(t), ctx.child("title"), size: headerSize, weight: .semibold, color: secondary)
        } ?? nil
        message = resolveDialogText(spec.message, ctx.child("message"), size: headerSize, weight: .regular, color: secondary)
        let list = presentationActions(spec, ctx)
        let accent = Color.accentColor.rgba(in: env)
        actionHandlers = list.filter { $0.role != .cancel }.map(\.activate) + [list.first(where: { $0.role == .cancel })?.activate]
        actions = list.filter { $0.role != .cancel }.map { action in
            textNode(action.title, size: actionSize, weight: .regular,
                     color: action.role == .destructive ? SystemColor.red.resolve(scheme) : accent, env: env)
        }
        cancel = textNode(list.first(where: { $0.role == .cancel })?.title ?? "Cancel", size: actionSize,
                          weight: .semibold, color: accent, env: env)
        separatorColor = SystemColor.separator.resolve(scheme)
        background = scheme == .dark ? AlertMetrics.backgroundDark : AlertMetrics.backgroundLight
        cancelBackground = DialogMetrics.cancelBackground.resolve(scheme)
        super.init(children: [title, message].compactMap { $0 } + actions + [cancel])
    }

    private var hasHeader: Bool { title != nil || message != nil }

    private func headerHeight(_ width: CGFloat) -> CGFloat {
        guard hasHeader else { return 0 }
        let glass = DialogMetrics.forDesign(design)
        let side = design.isGlass ? glass.headerPaddingSide : DialogMetrics.headerPaddingSide
        let w = width - side * 2
        var h = design.isGlass ? glass.headerPaddingTop + glass.headerPaddingBottom : DialogMetrics.headerPaddingTop + DialogMetrics.headerPaddingBottom
        if let title { h += title.sizeThatFits(ProposedViewSize(width: w, height: nil)).height }
        if let message {
            if title != nil { h += design.isGlass ? glass.titleMessageSpacing : DialogMetrics.titleMessageSpacing }
            h += message.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
        }
        return h
    }

    private func groupHeight(_ width: CGFloat) -> CGFloat {
        headerHeight(width) + CGFloat(actions.count) * DialogMetrics.rowHeight
    }

    override func measure(_ proposal: ProposedViewSize) -> CGSize {
        let width = proposal.width ?? 377
        if design.isGlass {
            return CGSize(width: width, height: headerHeight(width) + CGFloat(actions.count + 1) * DialogMetrics.forDesign(design).rowHeight + bottomPadding)
        }
        let group = groupHeight(width)
        return CGSize(width: width, height: (group > 0 ? group + DialogMetrics.cancelGap : 0) + DialogMetrics.rowHeight)
    }

    override func layout(size: CGSize, _ ctx: PlaceContext) {
        if design.isGlass { layoutGlass(size: size, ctx); return }
        let w = size.width - DialogMetrics.headerPaddingSide * 2
        let group = groupHeight(size.width)
        groupRect = CGRect(x: 0, y: 0, width: size.width, height: group)
        var y = DialogMetrics.headerPaddingTop
        hairlines = []
        if let title {
            let s = title.sizeThatFits(ProposedViewSize(width: w, height: nil))
            title.place(at: CGPoint(x: (size.width - s.width) / 2, y: y), size: s, ctx)
            y += s.height
        }
        if let message {
            if title != nil { y += DialogMetrics.titleMessageSpacing }
            let s = message.sizeThatFits(ProposedViewSize(width: w, height: nil))
            message.place(at: CGPoint(x: (size.width - s.width) / 2, y: y), size: s, ctx)
            y += s.height
        }
        y = headerHeight(size.width)
        for (i, action) in actions.enumerated() {
            if i > 0 || hasHeader { hairlines.append(CGRect(x: 0, y: y, width: size.width, height: ChromeMetrics.hairline)) }
            let s = action.sizeThatFits(ProposedViewSize(width: w, height: nil))
            action.place(at: CGPoint(x: (size.width - s.width) / 2, y: y + (DialogMetrics.rowHeight - s.height) / 2), size: s, ctx)
            y += DialogMetrics.rowHeight
        }
        cancelRect = CGRect(x: 0, y: size.height - DialogMetrics.rowHeight, width: size.width, height: DialogMetrics.rowHeight)
        let s = cancel.sizeThatFits(ProposedViewSize(width: w, height: nil))
        cancel.place(at: CGPoint(x: cancelRect.midX - s.width / 2, y: cancelRect.midY - s.height / 2), size: s, ctx)
    }

    /// Glass: one card; the header, then a row per action with the cancel action as the last row.
    private func layoutGlass(size: CGSize, _ ctx: PlaceContext) {
        let g = DialogMetrics.forDesign(design)
        let w = size.width - g.headerPaddingSide * 2
        var y = g.headerPaddingTop
        hairlines = []
        if let title {
            let s = title.sizeThatFits(ProposedViewSize(width: w, height: nil))
            title.place(at: CGPoint(x: (size.width - s.width) / 2, y: y), size: s, ctx)
            y += s.height
        }
        if let message {
            if title != nil { y += g.titleMessageSpacing }
            let s = message.sizeThatFits(ProposedViewSize(width: w, height: nil))
            message.place(at: CGPoint(x: (size.width - s.width) / 2, y: y), size: s, ctx)
            y += s.height
        }
        y = headerHeight(size.width)
        var cells: [CGRect] = []
        for (i, action) in (actions + [cancel]).enumerated() {
            if i > 0 || hasHeader {
                hairlines.append(CGRect(x: g.separatorInset, y: y, width: size.width - g.separatorInset * 2, height: ChromeMetrics.hairline))
            }
            let cell = CGRect(x: 0, y: y, width: size.width, height: g.rowHeight)
            cells.append(cell)
            let s = action.sizeThatFits(ProposedViewSize(width: w, height: nil))
            action.place(at: CGPoint(x: cell.midX - s.width / 2, y: cell.midY - s.height / 2), size: s, ctx)
            y += g.rowHeight
        }
        glassActionCells = cells
    }

    override func drawContent(_ p: Painter) {
        if design.isGlass {
            let g = DialogMetrics.forDesign(design)
            let bounds = CGRect(origin: .zero, size: frame.size)
            p.fillGlass(.roundedRect(bounds, radius: g.cornerRadius),
                        appearance: AlertMetrics.forDesign(design).appearance(scheme, design: design))
            for line in hairlines { p.fill(Path(line), with: .color(separatorColor), in: line) }
            drawChildren(p)
            return
        }
        if groupRect.height > 0 {
            drawPresentationMaterial(p, Path(roundedRect: groupRect, cornerRadius: DialogMetrics.cornerRadius, style: .continuous), tint: background)
            for line in hairlines { p.fill(Path(line), with: .color(separatorColor), in: line) }
        }
        p.fill(Path(roundedRect: cancelRect, cornerRadius: DialogMetrics.cornerRadius, style: .continuous), with: .color(cancelBackground), in: cancelRect)
        drawChildren(p)
    }
}
