import SwiftUI
import AppKit
import ScalarCore

// MARK: - Equatable Helpers (NaN-safe value comparisons)

private func doubleValuesEqual(_ a: Double, _ b: Double) -> Bool {
    (a.isNaN && b.isNaN) || a == b
}

private func optionalDoubleEqual(_ lhs: Double?, _ rhs: Double?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil):
        return true
    case let (l?, r?):
        return doubleValuesEqual(l, r)
    default:
        return false
    }
}

private func doubleArraysEqual(_ lhs: [Double], _ rhs: [Double]) -> Bool {
    guard lhs.count == rhs.count else { return false }
    for i in lhs.indices {
        if !doubleValuesEqual(lhs[i], rhs[i]) { return false }
    }
    return true
}

private func pointArraysEqual(_ lhs: [(x: Double, y: Double)], _ rhs: [(x: Double, y: Double)]) -> Bool {
    guard lhs.count == rhs.count else { return false }
    for i in lhs.indices {
        if !doubleValuesEqual(lhs[i].x, rhs[i].x) || !doubleValuesEqual(lhs[i].y, rhs[i].y) {
            return false
        }
    }
    return true
}

private func complexArraysEqual(_ lhs: [(re: Double, im: Double)], _ rhs: [(re: Double, im: Double)]) -> Bool {
    guard lhs.count == rhs.count else { return false }
    for i in lhs.indices {
        if !doubleValuesEqual(lhs[i].re, rhs[i].re) || !doubleValuesEqual(lhs[i].im, rhs[i].im) {
            return false
        }
    }
    return true
}

private func optionalRangeEqual(_ lhs: (Double, Double)?, _ rhs: (Double, Double)?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil):
        return true
    case let (l?, r?):
        return doubleValuesEqual(l.0, r.0) && doubleValuesEqual(l.1, r.1)
    default:
        return false
    }
}

// MARK: - View-Layer Plot Data Models

struct Plot2DSeries: Equatable, Sendable {
    let id: String
    let label: String
    let points: [(x: Double, y: Double)]
    let colorIndex: Int

    init(id: String, label: String, points: [(x: Double, y: Double)], colorIndex: Int) {
        self.id = id
        self.label = label
        self.points = points
        self.colorIndex = colorIndex
    }

    static func == (lhs: Plot2DSeries, rhs: Plot2DSeries) -> Bool {
        lhs.id == rhs.id &&
        lhs.label == rhs.label &&
        lhs.colorIndex == rhs.colorIndex &&
        pointArraysEqual(lhs.points, rhs.points)
    }
}

struct Plot2DData: Equatable, Sendable {
    let points: [(x: Double, y: Double)]
    let roots: [(x: Double, y: Double)]
    let extrema: [(x: Double, y: Double)]
    let label: String
    let overlays: [Plot2DSeries]
    let xRange: (Double, Double)?

    init(
        points: [(x: Double, y: Double)],
        roots: [(x: Double, y: Double)],
        extrema: [(x: Double, y: Double)],
        label: String,
        overlays: [Plot2DSeries] = [],
        xRange: (Double, Double)? = nil
    ) {
        self.points = points
        self.roots = roots
        self.extrema = extrema
        self.label = label
        self.overlays = overlays
        self.xRange = xRange
    }

    static func == (lhs: Plot2DData, rhs: Plot2DData) -> Bool {
        lhs.label == rhs.label &&
        lhs.overlays == rhs.overlays &&
        optionalRangeEqual(lhs.xRange, rhs.xRange) &&
        pointArraysEqual(lhs.points, rhs.points) &&
        pointArraysEqual(lhs.roots, rhs.roots) &&
        pointArraysEqual(lhs.extrema, rhs.extrema)
    }
}

struct BodeSeries: Equatable, Sendable {
    let id: String
    let label: String
    let freqs: [Double]
    let magDb: [Double]
    let phaseDeg: [Double]
    let colorIndex: Int

    init(
        id: String,
        label: String,
        freqs: [Double],
        magDb: [Double],
        phaseDeg: [Double],
        colorIndex: Int
    ) {
        self.id = id
        self.label = label
        self.freqs = freqs
        self.magDb = magDb
        self.phaseDeg = phaseDeg
        self.colorIndex = colorIndex
    }

    static func == (lhs: BodeSeries, rhs: BodeSeries) -> Bool {
        lhs.id == rhs.id &&
        lhs.label == rhs.label &&
        lhs.colorIndex == rhs.colorIndex &&
        doubleArraysEqual(lhs.freqs, rhs.freqs) &&
        doubleArraysEqual(lhs.magDb, rhs.magDb) &&
        doubleArraysEqual(lhs.phaseDeg, rhs.phaseDeg)
    }
}

struct BodePlotData: Equatable, Sendable {
    let freqs: [Double]
    let magDb: [Double]
    let phaseDeg: [Double]
    let cutoffHz: Double?
    let gainMarginDb: Double?
    let phaseMarginDeg: Double?
    let overlays: [BodeSeries]
    let label: String

    init(
        freqs: [Double],
        magDb: [Double],
        phaseDeg: [Double],
        cutoffHz: Double? = nil,
        gainMarginDb: Double? = nil,
        phaseMarginDeg: Double? = nil,
        overlays: [BodeSeries] = [],
        label: String = ""
    ) {
        self.freqs = freqs
        self.magDb = magDb
        self.phaseDeg = phaseDeg
        self.cutoffHz = cutoffHz
        self.gainMarginDb = gainMarginDb
        self.phaseMarginDeg = phaseMarginDeg
        self.overlays = overlays
        self.label = label
    }

    static func == (lhs: BodePlotData, rhs: BodePlotData) -> Bool {
        lhs.label == rhs.label &&
        optionalDoubleEqual(lhs.cutoffHz, rhs.cutoffHz) &&
        optionalDoubleEqual(lhs.gainMarginDb, rhs.gainMarginDb) &&
        optionalDoubleEqual(lhs.phaseMarginDeg, rhs.phaseMarginDeg) &&
        lhs.overlays == rhs.overlays &&
        doubleArraysEqual(lhs.freqs, rhs.freqs) &&
        doubleArraysEqual(lhs.magDb, rhs.magDb) &&
        doubleArraysEqual(lhs.phaseDeg, rhs.phaseDeg)
    }
}

struct PoleZeroData: Equatable, Sendable {
    let poles: [(re: Double, im: Double)]
    let zeros: [(re: Double, im: Double)]

    init(
        poles: [(re: Double, im: Double)],
        zeros: [(re: Double, im: Double)]
    ) {
        self.poles = poles
        self.zeros = zeros
    }

    static func == (lhs: PoleZeroData, rhs: PoleZeroData) -> Bool {
        complexArraysEqual(lhs.poles, rhs.poles) &&
        complexArraysEqual(lhs.zeros, rhs.zeros)
    }
}

enum PlotPayload: Equatable, Sendable {
    case cartesian(Plot2DData)
    case bode(BodePlotData)
    case poleZero(PoleZeroData)
}

// MARK: - Interactive 120fps PlotCanvasView (Apple Grapher / Stocks Craft)

/// High-performance native SwiftUI Canvas plotter supporting 2D Cartesian, Bode, and Pole-Zero plots
/// with smooth drag-pan, scroll-wheel zoom, debounced live range re-sampling, multi-curve overlays,
/// engineering analysis pills, subtle area gradients, frosted-glass crosshair readouts, and Retina PNG export.
struct PlotCanvasView: View {
    let payload: PlotPayload
    var compact: Bool = false
    var plotKey: String = ""
    var onRangeChange: ((Double, Double) -> Void)? = nil
    var onCopyPNG: (() -> Void)? = nil
    private var isExporting: Bool = false

    @State private var hoverLocation: CGPoint? = nil
    @State private var canvasSize: CGSize = .zero
    @State private var panOffset: CGSize = .zero
    @State private var dragStartOffset: CGSize = .zero
    @State private var zoomScale: CGFloat = 1.0
    @State private var isDragging: Bool = false
    @State private var awaitingResample: Bool = false
    @State private var hasCustomRange: Bool = false
    @State private var initialRange: (Double, Double)? = nil
    @State private var lastPayloadRange: (Double, Double)? = nil
    @State private var rangeDebounceTask: Task<Void, Never>? = nil
    @State private var copiedPNG: Bool = false
    /// The pointer is over the plot: the zoom controls show only then (or while zoomed or panned).
    @State private var isPointerInside: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private enum PayloadKind: Equatable {
        case cartesian, bode, poleZero
    }

    private var payloadKind: PayloadKind {
        switch payload {
        case .cartesian: return .cartesian
        case .bode: return .bode
        case .poleZero: return .poleZero
        }
    }

    /// Overlay curves are all drawn in the secondary ink (the molten gradient belongs to the
    /// primary curve alone); a dash pattern per overlay keeps them apart.
    private static let overlayDashes: [[CGFloat]] = [[], [6, 3], [2, 3], [8, 3, 2, 3], [4, 4]]

    init(
        payload: PlotPayload,
        compact: Bool = false,
        plotKey: String = "",
        onRangeChange: ((Double, Double) -> Void)? = nil,
        onCopyPNG: (() -> Void)? = nil
    ) {
        self.payload = payload
        self.compact = compact
        self.plotKey = plotKey
        self.onRangeChange = onRangeChange
        self.onCopyPNG = onCopyPNG
        self.isExporting = false
    }

    private init(exporting payload: PlotPayload) {
        self.payload = payload
        self.compact = false
        self.plotKey = ""
        self.onRangeChange = nil
        self.onCopyPNG = nil
        self.isExporting = true
    }

    /// Renders a crisp Retina PNG snapshot of the plot (including overlays, legend, and analysis metrics)
    /// without interactive overlays or AppKit scroll capture views.
    @MainActor
    static func renderPNG(
        payload: PlotPayload,
        size: CGSize = CGSize(width: 960, height: 560),
        colorScheme: ColorScheme = .light
    ) -> Data? {
        let exportView = PlotCanvasView(exporting: payload)
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, colorScheme)

        let renderer = ImageRenderer(content: exportView)
        renderer.proposedSize = ProposedViewSize(size)
        let screenScale = NSScreen.main?.backingScaleFactor ?? 2.0
        renderer.scale = max(screenScale, 2.0)

        guard let cgImage = renderer.cgImage else { return nil }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        rep.size = size
        return rep.representation(using: .png, properties: [:])
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    switch payload {
                    case .cartesian(let data):
                        cartesianCanvas(data)
                    case .bode(let data):
                        bodeCanvas(data)
                    case .poleZero(let data):
                        poleZeroCanvas(data)
                    }

                    // Transparent AppKit scroll-wheel interceptor for smooth trackpad/mouse zoom
                    if !isExporting {
                        ScrollWheelOverlay { deltaY, isPrecise in
                            // Trackpad precise deltas are small per-frame pixels; mouse wheels are discrete ticks
                            let sensitivity: CGFloat = isPrecise ? 0.008 : 0.08
                            let clampedStep = min(max(deltaY * sensitivity, -0.35), 0.35)
                            let factor = exp(clampedStep)
                            zoomScale = min(max(zoomScale * factor, 0.2), 25.0)
                            scheduleRangeChange()
                        }
                    }

                    // Floating frosted-glass crosshair readout pill (consistent 12pt corner inset inside plot area)
                    if !isExporting, let readout = computeHoverReadout(in: geo.size) {
                        frostedReadoutPill(readout)
                            .padding(.leading, readoutLeadingInset)
                            .padding(.top, 12)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
                .onAppear {
                    canvasSize = geo.size
                    let r = payloadDataRange(for: payload)
                    if initialRange == nil { initialRange = r }
                    lastPayloadRange = r
                }
                .onChange(of: geo.size) { _, newSize in canvasSize = newSize }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        guard !isExporting else { return }
                        isDragging = true
                        rangeDebounceTask?.cancel()
                        rangeDebounceTask = nil
                        panOffset = CGSize(
                            width: dragStartOffset.width + value.translation.width,
                            height: dragStartOffset.height + value.translation.height
                        )
                    }
                    .onEnded { _ in
                        guard !isExporting else { return }
                        isDragging = false
                        dragStartOffset = panOffset
                        scheduleRangeChange()
                    }
            )
            .onContinuousHover { phase in
                guard !isExporting else { return }
                switch phase {
                case .active(let pt):
                    hoverLocation = pt
                case .ended:
                    hoverLocation = nil
                }
            }

            // Bottom-left whisper-quiet multi-curve legend pill when overlays are present
            if !legendEntries.isEmpty {
                overlayLegendPill
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.leading, readoutLeadingInset)
                    .padding(.bottom, (compact ? 26 : 30) + 8)
                    .allowsHitTesting(false)
            }

            // Bottom-right subtle engineering analysis metrics pills (Bode GM/PM, Pole-Zero stability)
            if !compact {
                engineeringMetricsOverlay
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 22 + 8)
                    .padding(.bottom, 30 + 8)
                    .allowsHitTesting(false)
            }

            if !compact && !isExporting && (isPointerInside || zoomScale != 1.0 || panOffset != .zero || hasCustomRange) {
                zoomControls
                    .padding(12)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.14), value: isPointerInside)
        .onHover { hovering in
            guard !isExporting else { return }
            isPointerInside = hovering
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(plotSurfaceBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07),
                    lineWidth: 0.5
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onChange(of: plotKey) { _, _ in
            resetInteractionState(resetCustomRange: true)
        }
        .onChange(of: payloadKind) { _, _ in
            resetInteractionState(resetCustomRange: true)
        }
        .onChange(of: payload) { _, newPayload in
            handlePayloadUpdate(newPayload)
        }
        .onDisappear {
            rangeDebounceTask?.cancel()
            rangeDebounceTask = nil
        }
    }

    // MARK: - Live Re-Sampling & State Reset

    private func resetInteractionState(resetCustomRange: Bool) {
        rangeDebounceTask?.cancel()
        rangeDebounceTask = nil
        panOffset = .zero
        dragStartOffset = .zero
        zoomScale = 1.0
        isDragging = false
        awaitingResample = false
        if resetCustomRange {
            hasCustomRange = false
            let r = payloadDataRange(for: payload)
            initialRange = r
            lastPayloadRange = r
        }
    }

    private func handlePayloadUpdate(_ newPayload: PlotPayload) {
        let newRange = payloadDataRange(for: newPayload)
        if initialRange == nil {
            initialRange = newRange
        }

        let rangeChanged: Bool = {
            guard let old = lastPayloadRange, let new = newRange else { return false }
            let span = max(abs(old.1 - old.0), 1e-12)
            return abs(new.0 - old.0) > span * 1e-4 || abs(new.1 - old.1) > span * 1e-4
        }()
        lastPayloadRange = newRange

        if awaitingResample || (onRangeChange != nil && rangeChanged) || (plotKey.isEmpty && onRangeChange == nil) {
            awaitingResample = false
            if !isDragging {
                panOffset = .zero
                dragStartOffset = .zero
                zoomScale = 1.0
            }
        }
    }

    private func scheduleRangeChange() {
        guard onRangeChange != nil, !isExporting else { return }
        switch payload {
        case .cartesian, .bode:
            break
        case .poleZero:
            return
        }

        rangeDebounceTask?.cancel()
        rangeDebounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, !isDragging else { return }
            emitVisibleRange()
        }
    }

    @MainActor
    private func emitVisibleRange() {
        guard let onRangeChange, canvasSize.width > 40, canvasSize.height > 40 else { return }
        switch payload {
        case .cartesian(let data):
            let b = cartesianBounds(data: data, size: canvasSize)
            guard b.xMin.isFinite, b.xMax.isFinite, b.xMax - b.xMin > 1e-12 else { return }
            awaitingResample = true
            hasCustomRange = true
            onRangeChange(b.xMin, b.xMax)

        case .bode(let data):
            let b = bodeBounds(data: data, size: canvasSize)
            let fMin = max(1e-9, pow(10.0, b.logMin))
            let fMax = min(1e15, pow(10.0, b.logMax))
            guard fMin.isFinite, fMax.isFinite, fMax > fMin * 1.01 else { return }
            awaitingResample = true
            hasCustomRange = true
            onRangeChange(fMin, fMax)

        case .poleZero:
            break
        }
    }

    private func payloadDataRange(for payload: PlotPayload) -> (Double, Double)? {
        switch payload {
        case .cartesian(let data):
            if let xr = data.xRange, xr.0.isFinite, xr.1.isFinite, xr.1 > xr.0 {
                return xr
            }
            var minX = Double.infinity
            var maxX = -Double.infinity
            for pt in data.points where pt.x.isFinite && pt.y.isFinite {
                minX = min(minX, pt.x)
                maxX = max(maxX, pt.x)
            }
            for s in data.overlays {
                for pt in s.points where pt.x.isFinite && pt.y.isFinite {
                    minX = min(minX, pt.x)
                    maxX = max(maxX, pt.x)
                }
            }
            if minX.isFinite, maxX.isFinite, maxX > minX {
                return (minX, maxX)
            }
            return nil

        case .bode(let data):
            var minF = Double.infinity
            var maxF = -Double.infinity
            for f in data.freqs where f.isFinite && f > 0 {
                minF = min(minF, f)
                maxF = max(maxF, f)
            }
            for s in data.overlays {
                for f in s.freqs where f.isFinite && f > 0 {
                    minF = min(minF, f)
                    maxF = max(maxF, f)
                }
            }
            if minF.isFinite, maxF.isFinite, maxF > minF {
                return (minF, maxF)
            }
            return nil

        case .poleZero:
            return nil
        }
    }

    // MARK: - Surface & Styling Helpers

    private var plotSurfaceBackground: Color {
        if isExporting {
            return colorScheme == .dark ? Color(white: 0.11) : Color.white
        }
        if compact {
            return colorScheme == .dark ? Color.black.opacity(0.14) : Color.white.opacity(0.24)
        }
        return colorScheme == .dark
            ? Color.black.opacity(0.18)
            : Color(nsColor: .controlBackgroundColor).opacity(0.72)
    }

    private var readoutLeadingInset: CGFloat {
        switch payload {
        case .cartesian:
            return (compact ? 46 : 56) + 12
        case .bode:
            return (compact ? 54 : 62) + 12
        case .poleZero:
            return (compact ? 48 : 56) + 12
        }
    }

    private func overlayColor(for index: Int) -> Color {
        ScalarBrand.inkSecondary
    }

    private func overlayDash(for index: Int) -> [CGFloat] {
        let count = Self.overlayDashes.count
        let safeIdx = ((index % count) + count) % count
        return Self.overlayDashes[safeIdx]
    }

    @ViewBuilder
    private func frostedPillSurface<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if isExporting {
            content()
                .background(
                    Capsule()
                        .fill(colorScheme == .dark ? Color(white: 0.16).opacity(0.92) : Color.white.opacity(0.92))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10),
                            lineWidth: 0.5
                        )
                )
        } else {
            content()
                .scalarGlassCapsule(interactive: false)
        }
    }

    private func frostedReadoutPill(_ text: String) -> some View {
        frostedPillSurface {
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .frame(height: 26)
        }
    }

    private var glassInk: Color {
        ScalarBrand.ink
    }

    // MARK: - Multi-Curve Legend & Engineering Metrics Overlays

    private struct LegendEntry: Identifiable {
        let id: String
        let label: String
        /// The primary curve's swatch is molten glass; overlays show their ink and dash.
        var isPrimary: Bool = false
        var dash: [CGFloat] = []
    }

    private var legendEntries: [LegendEntry] {
        switch payload {
        case .cartesian(let data):
            guard !data.overlays.isEmpty else { return [] }
            let primaryLabel = data.label.isEmpty ? "Primary" : data.label
            var items = [LegendEntry(id: "__primary__", label: primaryLabel, isPrimary: true)]
            items.append(contentsOf: data.overlays.map {
                LegendEntry(id: $0.id, label: $0.label, dash: overlayDash(for: $0.colorIndex))
            })
            return items

        case .bode(let data):
            guard !data.overlays.isEmpty else { return [] }
            let primaryLabel = data.label.isEmpty ? "Primary" : data.label
            var items = [LegendEntry(id: "__primary__", label: primaryLabel, isPrimary: true)]
            items.append(contentsOf: data.overlays.map {
                LegendEntry(id: $0.id, label: $0.label, dash: overlayDash(for: $0.colorIndex))
            })
            return items

        case .poleZero:
            return []
        }
    }

    @ViewBuilder
    private func legendSwatch(_ entry: LegendEntry) -> some View {
        if entry.isPrimary {
            Capsule()
                .fill(LinearGradient(gradient: ScalarBrand.moltenGradient, startPoint: .leading, endPoint: .trailing))
                .frame(width: 12, height: 3)
                .frame(width: 12, height: 6)
        } else {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 3))
                path.addLine(to: CGPoint(x: 12, y: 3))
            }
            .stroke(ScalarBrand.inkSecondary, style: StrokeStyle(lineWidth: 1.6, lineCap: .butt, dash: entry.dash))
            .frame(width: 12, height: 6)
        }
    }

    private var overlayLegendPill: some View {
        frostedPillSurface {
            HStack(spacing: 10) {
                ForEach(Array(legendEntries.prefix(5))) { entry in
                    HStack(spacing: 5) {
                        legendSwatch(entry)
                        Text(entry.label)
                            .font(.system(size: compact ? 9.5 : 10, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.88))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: compact ? 72 : 96, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(height: compact ? 22 : 24)
        }
    }

    @ViewBuilder
    private var engineeringMetricsOverlay: some View {
        switch payload {
        case .cartesian:
            EmptyView()

        case .bode(let data):
            let validGM: Double? = data.gainMarginDb.flatMap { $0.isFinite ? $0 : nil }
            let validPM: Double? = data.phaseMarginDeg.flatMap { $0.isFinite ? $0 : nil }
            if validGM != nil || validPM != nil {
                HStack(spacing: 6) {
                    if let gm = validGM {
                        frostedPillSurface {
                            HStack(spacing: 4) {
                                Text("GM")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Text(String(format: "%.1f dB", gm))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(gm < 0 ? Color.red : Color.primary)
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                        }
                    }
                    if let pm = validPM {
                        frostedPillSurface {
                            HStack(spacing: 4) {
                                Text("PM")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Text(String(format: "%.1f°", pm))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(pm < 0 ? Color.red : (pm < 30 ? ScalarBrand.accentText : Color.primary))
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                        }
                    }
                }
            }

        case .poleZero(let data):
            HStack(spacing: 6) {
                if let stability = poleZeroStability(data) {
                    frostedPillSurface {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(stability.color)
                                .frame(width: 6, height: 6)
                            Text(stability.label)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(stability.color)
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                    }
                }
                frostedPillSurface {
                    HStack(spacing: 5) {
                        Text("\(data.poles.count)P")
                            .foregroundStyle(.red.opacity(0.88))
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text("\(data.zeros.count)Z")
                            .foregroundStyle(ScalarBrand.accentText)
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                }
            }
        }
    }

    private func poleZeroStability(_ data: PoleZeroData) -> (label: String, color: Color)? {
        guard !data.poles.isEmpty else { return nil }
        if data.poles.contains(where: { $0.re > 1e-9 }) {
            return ("Unstable", .red)
        }
        if data.poles.contains(where: { abs($0.re) <= 1e-9 }) {
            return ("Marginal", ScalarBrand.accentText)
        }
        return ("BIBO Stable", .green)
    }

    // MARK: - Floating Zoom & Export Controls

    private var zoomControls: some View {
        ScalarGlassContainer(spacing: 4) {
            HStack(spacing: 2) {
                Button {
                    withAnimation(.snappy(duration: 0.16, extraBounce: 0.0)) {
                        zoomScale = min(zoomScale * 1.25, 25.0)
                    }
                    scheduleRangeChange()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(glassInk)
                        .frame(width: 26, height: 24)
                }
                .buttonStyle(.plain)
                .help("Zoom In")
                .accessibilityLabel("Zoom In")

                HairlineDivider(axis: .vertical)
                    .frame(height: 12)

                Button {
                    withAnimation(.snappy(duration: 0.16, extraBounce: 0.0)) {
                        zoomScale = max(zoomScale / 1.25, 0.2)
                    }
                    scheduleRangeChange()
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(glassInk)
                        .frame(width: 26, height: 24)
                }
                .buttonStyle(.plain)
                .help("Zoom Out")
                .accessibilityLabel("Zoom Out")

                if zoomScale != 1.0 || panOffset != .zero || hasCustomRange {
                    HairlineDivider(axis: .vertical)
                        .frame(height: 12)

                    Button {
                        rangeDebounceTask?.cancel()
                        rangeDebounceTask = nil
                        if let onRangeChange, hasCustomRange, let initial = initialRange {
                            hasCustomRange = false
                            zoomScale = 1.0
                            panOffset = .zero
                            dragStartOffset = .zero
                            awaitingResample = true
                            onRangeChange(initial.0, initial.1)
                        } else {
                            withAnimation(.smooth(duration: 0.22)) {
                                zoomScale = 1.0
                                panOffset = .zero
                                dragStartOffset = .zero
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(glassInk)
                            .frame(width: 26, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("Reset Zoom & Pan")
                    .accessibilityLabel("Reset Zoom and Pan")
                    .transition(.opacity)
                }

                if let onCopyPNG {
                    HairlineDivider(axis: .vertical)
                        .frame(height: 12)

                    Button {
                        onCopyPNG()
                        withAnimation(.snappy(duration: 0.18, extraBounce: 0.0)) {
                            copiedPNG = true
                        }
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(1150))
                            withAnimation(.easeOut(duration: 0.16)) {
                                copiedPNG = false
                            }
                        }
                    } label: {
                        Image(systemName: copiedPNG ? "checkmark" : "photo")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(copiedPNG ? ScalarBrand.accentText : glassInk)
                            .frame(width: 26, height: 24)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain)
                    .help("Copy Plot as PNG")
                    .accessibilityLabel("Copy Plot as PNG")
                }
            }
            .padding(.horizontal, 3)
            .frame(height: 30)
            .scalarGlassCapsule(interactive: true)
        }
    }

    // MARK: - Hover Readout Computation (for Frosted-Glass Pill)

    private func computeHoverReadout(in size: CGSize) -> String? {
        guard let hover = hoverLocation, size.width > 40, size.height > 40 else { return nil }
        switch payload {
        case .cartesian(let data):
            let bounds = cartesianBounds(data: data, size: size)
            guard bounds.plotRect.contains(hover), !bounds.finite.isEmpty else { return nil }
            let hoverXVal = bounds.xMin + Double((hover.x - bounds.plotRect.minX) / bounds.plotRect.width) * (bounds.xMax - bounds.xMin)
            guard let nearest = bounds.finite.min(by: { abs($0.x - hoverXVal) < abs($1.x - hoverXVal) }) else { return nil }
            return "x = \(formatReadout(nearest.x))   y = \(formatReadout(nearest.y))"

        case .bode(let data):
            let bounds = bodeBounds(data: data, size: size)
            guard bounds.count >= 2, hover.x >= bounds.magRect.minX, hover.x <= bounds.magRect.maxX else { return nil }
            let targetLogF = bounds.logMin + Double((hover.x - bounds.magRect.minX) / bounds.magRect.width) * (bounds.logMax - bounds.logMin)
            guard let idx = (0..<bounds.count).min(by: { abs(bounds.logFreqs[$0] - targetLogF) < abs(bounds.logFreqs[$1] - targetLogF) }) else { return nil }
            let fStr = formatFreqTick(data.freqs[idx])
            let mStr = String(format: "%.2f dB", data.magDb[idx])
            let pStr = String(format: "%.1f°", data.phaseDeg[idx])
            return "\(fStr)  ·  \(mStr)  ·  \(pStr)"

        case .poleZero(let data):
            let b = poleZeroBounds(data: data, size: size)
            let plotRect = b.plotRect
            guard plotRect.contains(hover) else { return nil }
            func mapRe(_ re: Double) -> CGFloat { plotRect.minX + CGFloat((re - b.reMin) / (b.reMax - b.reMin)) * plotRect.width }
            func mapIm(_ im: Double) -> CGFloat { plotRect.maxY - CGFloat((im - b.imMin) / (b.imMax - b.imMin)) * plotRect.height }

            var bestLabel: String?
            var bestDist = 28.0
            for p in data.poles {
                let d = hypot(Double(mapRe(p.re) - hover.x), Double(mapIm(p.im) - hover.y))
                if d < bestDist { bestDist = d; bestLabel = "Pole  \(formatComplex(re: p.re, im: p.im))" }
            }
            for z in data.zeros {
                let d = hypot(Double(mapRe(z.re) - hover.x), Double(mapIm(z.im) - hover.y))
                if d < bestDist { bestDist = d; bestLabel = "Zero  \(formatComplex(re: z.re, im: z.im))" }
            }
            return bestLabel
        }
    }

    // MARK: - 2D Cartesian Renderer

    private struct CartesianBounds {
        let plotRect: CGRect
        let finite: [(x: Double, y: Double)]
        let xMin: Double
        let xMax: Double
        let yMin: Double
        let yMax: Double
    }

    private func cartesianBounds(data: Plot2DData, size: CGSize) -> CartesianBounds {
        let padLeft: CGFloat = compact ? 46 : 56
        let padRight: CGFloat = compact ? 18 : 22
        let padTop: CGFloat = compact ? 14 : 18
        let padBottom: CGFloat = compact ? 26 : 30
        let plotRect = CGRect(
            x: padLeft,
            y: padTop,
            width: max(20, size.width - padLeft - padRight),
            height: max(20, size.height - padTop - padBottom)
        )

        let finite = data.points.filter { $0.x.isFinite && $0.y.isFinite }
        var allFinite = finite
        for overlay in data.overlays {
            allFinite.append(contentsOf: overlay.points.filter { $0.x.isFinite && $0.y.isFinite })
        }

        let rawXMin: Double
        let rawXMax: Double
        if let xr = data.xRange, xr.0.isFinite, xr.1.isFinite, xr.1 > xr.0 {
            rawXMin = xr.0
            rawXMax = xr.1
        } else {
            rawXMin = allFinite.map(\.x).min() ?? -10
            rawXMax = allFinite.map(\.x).max() ?? 10
        }

        let ys = allFinite.map(\.y).sorted()
        let rawYMin: Double
        let rawYMax: Double
        if ys.count >= 10 {
            let p5 = ys[ys.count / 20]
            let p95 = ys[(ys.count * 19) / 20]
            let span = max(abs(p95 - p5), 1e-6)
            rawYMin = max(ys.first ?? p5, p5 - span * 0.25)
            rawYMax = min(ys.last ?? p95, p95 + span * 0.25)
        } else {
            rawYMin = ys.first ?? -5
            rawYMax = ys.last ?? 5
        }

        let baseXSpan = max(rawXMax - rawXMin, 1e-6)
        let baseYSpan = max(rawYMax - rawYMin, 1e-6)
        let xMid = (rawXMin + rawXMax) * 0.5
        let yMid = (rawYMin + rawYMax) * 0.5

        let xSpan = baseXSpan / Double(zoomScale)
        let ySpan = (baseYSpan * 1.18) / Double(zoomScale)

        let dxShift = -Double(panOffset.width / plotRect.width) * xSpan
        let dyShift = Double(panOffset.height / plotRect.height) * ySpan

        return CartesianBounds(
            plotRect: plotRect,
            finite: finite,
            xMin: xMid - xSpan * 0.5 + dxShift,
            xMax: xMid + xSpan * 0.5 + dxShift,
            yMin: yMid - ySpan * 0.5 + dyShift,
            yMax: yMid + ySpan * 0.5 + dyShift
        )
    }

    private func strokeCartesianSeries(
        points: [(x: Double, y: Double)],
        in layer: inout GraphicsContext,
        plotRect: CGRect,
        mapX: (Double) -> CGFloat,
        mapY: (Double) -> CGFloat,
        color: Color,
        shading: GraphicsContext.Shading? = nil,
        dash: [CGFloat] = [],
        lineWidth: CGFloat,
        fillArea: Bool
    ) {
        var curve = Path()
        var areaSegments: [[CGPoint]] = []
        var currentSegment: [CGPoint] = []
        var penDown = false
        var prevY: CGFloat = 0

        for pt in points {
            guard pt.x.isFinite && pt.y.isFinite else {
                if fillArea && currentSegment.count >= 2 { areaSegments.append(currentSegment) }
                currentSegment = []
                penDown = false
                continue
            }
            let px = mapX(pt.x)
            let py = mapY(pt.y)
            if penDown && abs(py - prevY) > plotRect.height * 1.4 {
                if fillArea && currentSegment.count >= 2 { areaSegments.append(currentSegment) }
                currentSegment = []
                penDown = false
            }
            let cgPt = CGPoint(x: px, y: py)
            if !penDown {
                curve.move(to: cgPt)
                penDown = true
            } else {
                curve.addLine(to: cgPt)
            }
            if fillArea {
                currentSegment.append(cgPt)
            }
            prevY = py
        }
        if fillArea && currentSegment.count >= 2 { areaSegments.append(currentSegment) }

        if fillArea {
            // Orange light pooled under the curve, as on the website (22% fading to nothing).
            let areaGradient = Gradient(colors: [
                color.opacity(0.22),
                color.opacity(0.0)
            ])
            for seg in areaSegments {
                var fillPath = Path()
                fillPath.move(to: CGPoint(x: seg.first!.x, y: plotRect.maxY))
                for p in seg {
                    fillPath.addLine(to: p)
                }
                fillPath.addLine(to: CGPoint(x: seg.last!.x, y: plotRect.maxY))
                fillPath.closeSubpath()
                layer.fill(
                    fillPath,
                    with: .linearGradient(
                        areaGradient,
                        startPoint: CGPoint(x: plotRect.midX, y: plotRect.minY),
                        endPoint: CGPoint(x: plotRect.midX, y: plotRect.maxY)
                    )
                )
            }
        }

        layer.stroke(
            curve,
            with: shading ?? .color(color),
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round, dash: dash)
        )
    }

    private func cartesianCanvas(_ data: Plot2DData) -> some View {
        Canvas { context, size in
            let b = cartesianBounds(data: data, size: size)
            let plotRect = b.plotRect

            func mapX(_ x: Double) -> CGFloat {
                plotRect.minX + CGFloat((x - b.xMin) / (b.xMax - b.xMin)) * plotRect.width
            }
            func mapY(_ y: Double) -> CGFloat {
                plotRect.maxY - CGFloat((y - b.yMin) / (b.yMax - b.yMin)) * plotRect.height
            }

            let gridColor = Color.primary.opacity(0.055)
            let axisColor = Color.primary.opacity(0.20)
            let labelColor = Color.secondary.opacity(0.75)

            // Whisper-quiet 0.5pt grid lines
            var lastXLabelX: CGFloat = -.greatestFiniteMagnitude
            for tx in niceTicks(min: b.xMin, max: b.xMax, count: compact ? 5 : 7) {
                let px = mapX(tx)
                var line = Path()
                line.move(to: CGPoint(x: px, y: plotRect.minY))
                line.addLine(to: CGPoint(x: px, y: plotRect.maxY))
                context.stroke(line, with: .color(gridColor), lineWidth: 0.5)

                let clampedX = min(max(px, plotRect.minX + 10), size.width - 16)
                if clampedX - lastXLabelX >= 34 {
                    let text = Text(formatTick(tx))
                        .font(.system(size: 9.5))
                        .monospacedDigit()
                        .foregroundStyle(labelColor)
                    context.draw(text, at: CGPoint(x: clampedX, y: plotRect.maxY + 13), anchor: .center)
                    lastXLabelX = clampedX
                }
            }
            for ty in niceTicks(min: b.yMin, max: b.yMax, count: compact ? 4 : 6) {
                let py = mapY(ty)
                var line = Path()
                line.move(to: CGPoint(x: plotRect.minX, y: py))
                line.addLine(to: CGPoint(x: plotRect.maxX, y: py))
                context.stroke(line, with: .color(gridColor), lineWidth: 0.5)

                let text = Text(formatTick(ty))
                    .font(.system(size: 9.5))
                    .monospacedDigit()
                    .foregroundStyle(labelColor)
                context.draw(text, at: CGPoint(x: plotRect.minX - 8, y: py), anchor: .trailing)
            }

            // Crisp main X/Y axes
            if b.yMin <= 0 && b.yMax >= 0 {
                let py = mapY(0)
                var axis = Path()
                axis.move(to: CGPoint(x: plotRect.minX, y: py))
                axis.addLine(to: CGPoint(x: plotRect.maxX, y: py))
                context.stroke(axis, with: .color(axisColor), lineWidth: 1.0)
            }
            if b.xMin <= 0 && b.xMax >= 0 {
                let px = mapX(0)
                var axis = Path()
                axis.move(to: CGPoint(x: px, y: plotRect.minY))
                axis.addLine(to: CGPoint(x: px, y: plotRect.maxY))
                context.stroke(axis, with: .color(axisColor), lineWidth: 1.0)
            }

            // Clipped overlay curves + primary curve + subtle Stocks-style area gradient + markers
            context.drawLayer { layer in
                layer.clip(to: Path(plotRect))

                // Overlay curves (drawn cleanly behind primary curve, without area fill)
                for overlay in data.overlays {
                    strokeCartesianSeries(
                        points: overlay.points,
                        in: &layer,
                        plotRect: plotRect,
                        mapX: mapX,
                        mapY: mapY,
                        color: overlayColor(for: overlay.colorIndex),
                        dash: overlayDash(for: overlay.colorIndex),
                        lineWidth: 1.65,
                        fillArea: false
                    )
                }

                // Primary curve + subtle vertical area fill
                strokeCartesianSeries(
                    points: data.points,
                    in: &layer,
                    plotRect: plotRect,
                    mapX: mapX,
                    mapY: mapY,
                    color: ScalarBrand.accent,
                    shading: ScalarBrand.moltenShading(across: plotRect),
                    lineWidth: compact ? 2.25 : 2.5,
                    fillArea: true
                )

                // Roots (solid ink dots, so they read against the molten curve)
                for root in data.roots {
                    let pt = CGPoint(x: mapX(root.x), y: mapY(root.y))
                    let dot = Path(ellipseIn: CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7))
                    layer.fill(dot, with: .color(ScalarBrand.ink))
                    layer.stroke(dot, with: .color(colorScheme == .dark ? .black.opacity(0.75) : .white), lineWidth: 1.2)
                }

                // Extrema (rings in the secondary ink)
                for ext in data.extrema {
                    let pt = CGPoint(x: mapX(ext.x), y: mapY(ext.y))
                    let dot = Path(ellipseIn: CGRect(x: pt.x - 3.75, y: pt.y - 3.75, width: 7.5, height: 7.5))
                    layer.fill(dot, with: .color(colorScheme == .dark ? Color(white: 0.14) : .white))
                    layer.stroke(dot, with: .color(ScalarBrand.inkSecondary), lineWidth: 1.6)
                }
            }

            // Hover crosshair + snapped dot (readout rendered as frosted SwiftUI pill overlay)
            if !isExporting, let hover = hoverLocation, plotRect.contains(hover), !b.finite.isEmpty {
                let hoverXVal = b.xMin + Double((hover.x - plotRect.minX) / plotRect.width) * (b.xMax - b.xMin)
                if let nearest = b.finite.min(by: { abs($0.x - hoverXVal) < abs($1.x - hoverXVal) }) {
                    let sx = mapX(nearest.x)
                    let sy = mapY(nearest.y)

                    var vLine = Path()
                    vLine.move(to: CGPoint(x: sx, y: plotRect.minY))
                    vLine.addLine(to: CGPoint(x: sx, y: plotRect.maxY))
                    context.stroke(vLine, with: .color(Color.primary.opacity(0.22)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))

                    if plotRect.contains(CGPoint(x: sx, y: sy)) {
                        let halo = Path(ellipseIn: CGRect(x: sx - 8, y: sy - 8, width: 16, height: 16))
                        context.fill(halo, with: .color(ScalarBrand.accent.opacity(0.18)))
                        let marker = Path(ellipseIn: CGRect(x: sx - 4.5, y: sy - 4.5, width: 9, height: 9))
                        context.fill(marker, with: .color(ScalarBrand.surface))
                        context.stroke(marker, with: .color(ScalarBrand.accent), lineWidth: 2.25)
                    }
                }
            }
        }
    }

    // MARK: - Bode Plot Renderer (Dual-Pane Mag dB + Phase deg)

    private struct BodeBounds {
        let magRect: CGRect
        let phaseRect: CGRect
        let count: Int
        let logFreqs: [Double]
        let logMin: Double
        let logMax: Double
        let magMin: Double
        let magMax: Double
        let phaseMin: Double
        let phaseMax: Double
    }

    private func bodeBounds(data: BodePlotData, size: CGSize) -> BodeBounds {
        let padLeft: CGFloat = compact ? 54 : 62
        let padRight: CGFloat = compact ? 18 : 22
        let padTop: CGFloat = compact ? 14 : 18
        let padBottom: CGFloat = compact ? 26 : 30
        let gap: CGFloat = compact ? 18 : 24

        let totalH = max(40, size.height - padTop - padBottom - gap)
        let magRect = CGRect(x: padLeft, y: padTop, width: max(20, size.width - padLeft - padRight), height: totalH * 0.54)
        let phaseRect = CGRect(x: padLeft, y: magRect.maxY + gap, width: magRect.width, height: totalH * 0.46)

        let count = min(data.freqs.count, data.magDb.count, data.phaseDeg.count)
        let logFreqs = count > 0 ? data.freqs.prefix(count).map { log10(max($0, 1e-12)) } : []

        var allLogFreqs = logFreqs
        var allFiniteMag = Array(data.magDb.prefix(count).filter(\.isFinite))
        var allFinitePhase = Array(data.phaseDeg.prefix(count).filter(\.isFinite))

        for overlay in data.overlays {
            let oCount = min(overlay.freqs.count, overlay.magDb.count, overlay.phaseDeg.count)
            guard oCount > 0 else { continue }
            allLogFreqs.append(contentsOf: overlay.freqs.prefix(oCount).map { log10(max($0, 1e-12)) })
            allFiniteMag.append(contentsOf: overlay.magDb.prefix(oCount).filter(\.isFinite))
            allFinitePhase.append(contentsOf: overlay.phaseDeg.prefix(oCount).filter(\.isFinite))
        }

        let rawLogMin = allLogFreqs.min() ?? 0
        let rawLogMax = allLogFreqs.max() ?? 6
        let logSpan = max(rawLogMax - rawLogMin, 1.0) / Double(zoomScale)
        let logMid = (rawLogMin + rawLogMax) * 0.5
        let logShift = -Double(panOffset.width / magRect.width) * logSpan

        let magMin = floor(((allFiniteMag.min() ?? -60) - 6) / 10) * 10
        let magMax = ceil(((allFiniteMag.max() ?? 10) + 6) / 10) * 10

        // Phase axis: the 45° gridlines just around the curve (an RC filter gets 0° to −90°, not
        // −180° to 45°). Half a degree of tolerance keeps a curve that ends exactly on a gridline
        // from adding an empty band; at least two bands are shown.
        let phaseLo = allFinitePhase.min() ?? -180
        let phaseHi = allFinitePhase.max() ?? 0
        var phaseMin = floor((phaseLo + 0.5) / 45) * 45
        var phaseMax = ceil((phaseHi - 0.5) / 45) * 45
        if phaseMax - phaseMin < 90 {
            let center = (phaseMin + phaseMax) * 0.5
            phaseMin = floor((center - 45) / 45) * 45
            phaseMax = phaseMin + 90
        }

        return BodeBounds(
            magRect: magRect,
            phaseRect: phaseRect,
            count: count,
            logFreqs: logFreqs,
            logMin: logMid - logSpan * 0.5 + logShift,
            logMax: logMid + logSpan * 0.5 + logShift,
            magMin: magMin,
            magMax: magMax,
            phaseMin: phaseMin,
            phaseMax: phaseMax
        )
    }

    private func bodeCanvas(_ data: BodePlotData) -> some View {
        Canvas { context, size in
            let b = bodeBounds(data: data, size: size)
            let hasAnyOverlay = data.overlays.contains { min($0.freqs.count, $0.magDb.count, $0.phaseDeg.count) >= 2 }
            guard b.count >= 2 || hasAnyOverlay else { return }

            let magRect = b.magRect
            let phaseRect = b.phaseRect

            func mapLogX(_ logF: Double) -> CGFloat {
                magRect.minX + CGFloat((logF - b.logMin) / (b.logMax - b.logMin)) * magRect.width
            }
            func mapMagY(_ db: Double) -> CGFloat {
                magRect.maxY - CGFloat((db - b.magMin) / max(b.magMax - b.magMin, 1)) * magRect.height
            }
            func mapPhaseY(_ deg: Double) -> CGFloat {
                phaseRect.maxY - CGFloat((deg - b.phaseMin) / max(b.phaseMax - b.phaseMin, 1)) * phaseRect.height
            }

            let gridMajor = Color.primary.opacity(0.07)
            let gridMinor = Color.primary.opacity(0.03)
            let labelColor = Color.secondary.opacity(0.75)

            // Log frequency gridlines across both subplots
            let startDec = max(-12, Int(floor(b.logMin)))
            let endDec = min(18, Int(ceil(b.logMax)))
            var lastFreqLabelX: CGFloat = -.greatestFiniteMagnitude
            if startDec <= endDec {
                for dec in startDec...endDec {
                    for mult in 1...9 {
                        let lf = Double(dec) + log10(Double(mult))
                        guard lf >= b.logMin && lf <= b.logMax else { continue }
                        let px = mapLogX(lf)
                        let col = mult == 1 ? gridMajor : gridMinor
                        for r in [magRect, phaseRect] {
                            var line = Path()
                            line.move(to: CGPoint(x: px, y: r.minY))
                            line.addLine(to: CGPoint(x: px, y: r.maxY))
                            context.stroke(line, with: .color(col), lineWidth: 0.5)
                        }
                        if mult == 1 {
                            let clampedX = min(max(px, phaseRect.minX + 12), size.width - 18)
                            if clampedX - lastFreqLabelX >= 36 {
                                let fVal = pow(10.0, Double(dec))
                                let lbl = Text(formatFreqTick(fVal))
                                    .font(.system(size: 9))
                                    .monospacedDigit()
                                    .foregroundStyle(labelColor)
                                context.draw(lbl, at: CGPoint(x: clampedX, y: phaseRect.maxY + 13), anchor: .center)
                                lastFreqLabelX = clampedX
                            }
                        }
                    }
                }
            }

            // Magnitude horizontal grid & labels
            for db in niceTicks(min: b.magMin, max: b.magMax, count: compact ? 3 : 5) {
                let py = mapMagY(db)
                var line = Path()
                line.move(to: CGPoint(x: magRect.minX, y: py))
                line.addLine(to: CGPoint(x: magRect.maxX, y: py))
                context.stroke(line, with: .color(gridMajor), lineWidth: 0.5)
                let lbl = Text("\(Int(db.rounded())) dB")
                    .font(.system(size: 8.5))
                    .monospacedDigit()
                    .foregroundStyle(labelColor)
                context.draw(lbl, at: CGPoint(x: magRect.minX - 8, y: py), anchor: .trailing)
            }

            // Phase horizontal grid & labels
            for deg in stride(from: b.phaseMin, through: b.phaseMax, by: 45.0) {
                let py = mapPhaseY(deg)
                var line = Path()
                line.move(to: CGPoint(x: phaseRect.minX, y: py))
                line.addLine(to: CGPoint(x: phaseRect.maxX, y: py))
                context.stroke(line, with: .color(gridMajor), lineWidth: 0.5)
                let lbl = Text("\(Int(deg.rounded()))°")
                    .font(.system(size: 8.5))
                    .monospacedDigit()
                    .foregroundStyle(labelColor)
                context.draw(lbl, at: CGPoint(x: phaseRect.minX - 8, y: py), anchor: .trailing)
            }

            // Subtle -3 dB reference line & fc cutoff marker
            if b.magMin <= -3 && b.magMax >= -3 {
                let py3 = mapMagY(-3)
                var hLine = Path()
                hLine.move(to: CGPoint(x: magRect.minX, y: py3))
                hLine.addLine(to: CGPoint(x: magRect.maxX, y: py3))
                context.stroke(hLine, with: .color(ScalarBrand.accent.opacity(0.35)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            }

            if let fc = data.cutoffHz, fc > 0 {
                let lfc = log10(fc)
                if lfc >= b.logMin && lfc <= b.logMax {
                    let px = mapLogX(lfc)
                    for r in [magRect, phaseRect] {
                        var vLine = Path()
                        vLine.move(to: CGPoint(x: px, y: r.minY))
                        vLine.addLine(to: CGPoint(x: px, y: r.maxY))
                        context.stroke(vLine, with: .color(ScalarBrand.accent.opacity(0.6)), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3]))
                    }

                    // Place cutoff label in the open half of magRect (away from the curve and zoom controls)
                    let curveYAtFc: CGFloat = {
                        if b.count > 0,
                           let idx = (0..<b.count).min(by: { abs(b.logFreqs[$0] - lfc) < abs(b.logFreqs[$1] - lfc) }),
                           data.magDb[idx].isFinite {
                            return mapMagY(data.magDb[idx])
                        }
                        return mapMagY(-3)
                    }()
                    let placeNearBottom = curveYAtFc < magRect.midY
                    let labelY = placeNearBottom ? (magRect.maxY - 12) : (magRect.minY + 12)

                    let labelText = "−3 dB · \(formatFreqTick(fc))"
                    let resolved = context.resolve(
                        Text(labelText)
                            .font(.system(size: 9, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(ScalarBrand.onInk)
                    )
                    let textSize = resolved.measure(in: CGSize(width: magRect.width, height: 24))
                    let pillW = textSize.width + 10
                    let pillH = textSize.height + 4

                    let rightMargin: CGFloat = compact ? 6 : 136
                    let nearRightEdge = px + 8 + pillW > magRect.maxX - rightMargin
                    let pillX: CGFloat
                    if nearRightEdge {
                        pillX = max(magRect.minX + 6, px - 8 - pillW)
                    } else {
                        pillX = min(magRect.maxX - pillW - 6, px + 8)
                    }
                    let pillRect = CGRect(x: pillX, y: labelY - pillH * 0.5, width: pillW, height: pillH)
                    let pillPath = Path(roundedRect: pillRect, cornerRadius: pillH * 0.5)
                    context.fill(pillPath, with: .color(ScalarBrand.ink))
                    context.draw(resolved, at: CGPoint(x: pillRect.midX, y: pillRect.midY), anchor: .center)
                }
            }

            // Draw magnitude curves (overlays behind primary + subtle area fill)
            context.drawLayer { layer in
                layer.clip(to: Path(magRect))

                for overlay in data.overlays {
                    let oCount = min(overlay.freqs.count, overlay.magDb.count)
                    guard oCount >= 2 else { continue }
                    var oPath = Path()
                    var started = false
                    for i in 0..<oCount {
                        let f = overlay.freqs[i]
                        let db = overlay.magDb[i]
                        guard f.isFinite && f > 0 && db.isFinite else { started = false; continue }
                        let pt = CGPoint(x: mapLogX(log10(max(f, 1e-12))), y: mapMagY(db))
                        if !started { oPath.move(to: pt); started = true } else { oPath.addLine(to: pt) }
                    }
                    layer.stroke(
                        oPath,
                        with: .color(overlayColor(for: overlay.colorIndex)),
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: overlayDash(for: overlay.colorIndex))
                    )
                }

                if b.count >= 2 {
                    var path = Path()
                    var fillSegments: [[CGPoint]] = []
                    var currentSegment: [CGPoint] = []
                    var started = false
                    for i in 0..<b.count {
                        let db = data.magDb[i]
                        guard db.isFinite else {
                            if currentSegment.count >= 2 { fillSegments.append(currentSegment) }
                            currentSegment.removeAll(keepingCapacity: true)
                            started = false
                            continue
                        }
                        let pt = CGPoint(x: mapLogX(b.logFreqs[i]), y: mapMagY(db))
                        if !started { path.move(to: pt); started = true } else { path.addLine(to: pt) }
                        currentSegment.append(pt)
                    }
                    if currentSegment.count >= 2 { fillSegments.append(currentSegment) }
                    if !fillSegments.isEmpty {
                        let grad = Gradient(colors: [
                            ScalarBrand.accent.opacity(0.22),
                            ScalarBrand.accent.opacity(0.0)
                        ])
                        for seg in fillSegments {
                            var fillPath = Path()
                            fillPath.move(to: CGPoint(x: seg.first!.x, y: magRect.maxY))
                            for p in seg { fillPath.addLine(to: p) }
                            fillPath.addLine(to: CGPoint(x: seg.last!.x, y: magRect.maxY))
                            fillPath.closeSubpath()
                            layer.fill(
                                fillPath,
                                with: .linearGradient(
                                    grad,
                                    startPoint: CGPoint(x: magRect.midX, y: magRect.minY),
                                    endPoint: CGPoint(x: magRect.midX, y: magRect.maxY)
                                )
                            )
                        }
                    }
                    layer.stroke(path, with: ScalarBrand.moltenShading(across: magRect), style: StrokeStyle(lineWidth: compact ? 2.25 : 2.5, lineCap: .round, lineJoin: .round))
                }
            }

            // The cutoff on the curve: a hollow molten ring, as on the website.
            if let fc = data.cutoffHz, fc > 0, b.count > 0 {
                let lfc = log10(fc)
                if lfc >= b.logMin && lfc <= b.logMax,
                   let idx = (0..<b.count).min(by: { abs(b.logFreqs[$0] - lfc) < abs(b.logFreqs[$1] - lfc) }),
                   data.magDb[idx].isFinite {
                    let center = CGPoint(x: mapLogX(lfc), y: mapMagY(data.magDb[idx]))
                    if magRect.contains(center) {
                        let ring = Path(ellipseIn: CGRect(x: center.x - 4.5, y: center.y - 4.5, width: 9, height: 9))
                        context.fill(ring, with: .color(ScalarBrand.surface))
                        context.stroke(ring, with: .color(ScalarBrand.accent), lineWidth: 2.25)
                    }
                }
            }

            // Draw phase curves (overlays behind primary)
            context.drawLayer { layer in
                layer.clip(to: Path(phaseRect))

                for overlay in data.overlays {
                    let oCount = min(overlay.freqs.count, overlay.phaseDeg.count)
                    guard oCount >= 2 else { continue }
                    var oPath = Path()
                    var started = false
                    for i in 0..<oCount {
                        let f = overlay.freqs[i]
                        let deg = overlay.phaseDeg[i]
                        guard f.isFinite && f > 0 && deg.isFinite else { started = false; continue }
                        let pt = CGPoint(x: mapLogX(log10(max(f, 1e-12))), y: mapPhaseY(deg))
                        if !started { oPath.move(to: pt); started = true } else { oPath.addLine(to: pt) }
                    }
                    layer.stroke(
                        oPath,
                        with: .color(overlayColor(for: overlay.colorIndex).opacity(0.8)),
                        style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round, dash: overlayDash(for: overlay.colorIndex))
                    )
                }

                if b.count >= 2 {
                    var path = Path()
                    var started = false
                    for i in 0..<b.count {
                        let deg = data.phaseDeg[i]
                        guard deg.isFinite else { started = false; continue }
                        let pt = CGPoint(x: mapLogX(b.logFreqs[i]), y: mapPhaseY(deg))
                        if !started { path.move(to: pt); started = true } else { path.addLine(to: pt) }
                    }
                    layer.stroke(path, with: .color(ScalarBrand.inkSecondary), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            }

            // Crisp 0.5pt subplot frames
            let frameColor = Color.primary.opacity(0.10)
            context.stroke(Path(magRect), with: .color(frameColor), lineWidth: 0.5)
            context.stroke(Path(phaseRect), with: .color(frameColor), lineWidth: 0.5)

            // Synced hover crosshair
            if !isExporting, b.count >= 2, let hover = hoverLocation, hover.x >= magRect.minX && hover.x <= magRect.maxX {
                let targetLogF = b.logMin + Double((hover.x - magRect.minX) / magRect.width) * (b.logMax - b.logMin)
                if let idx = (0..<b.count).min(by: { abs(b.logFreqs[$0] - targetLogF) < abs(b.logFreqs[$1] - targetLogF) }) {
                    let sx = mapLogX(b.logFreqs[idx])
                    for r in [magRect, phaseRect] {
                        var vLine = Path()
                        vLine.move(to: CGPoint(x: sx, y: r.minY))
                        vLine.addLine(to: CGPoint(x: sx, y: r.maxY))
                        context.stroke(vLine, with: .color(Color.primary.opacity(0.24)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
                    }
                    let my = mapMagY(data.magDb[idx])
                    if magRect.contains(CGPoint(x: sx, y: my)) {
                        let dot = Path(ellipseIn: CGRect(x: sx - 4.5, y: my - 4.5, width: 9, height: 9))
                        context.fill(dot, with: .color(ScalarBrand.surface))
                        context.stroke(dot, with: .color(ScalarBrand.accent), lineWidth: 2.25)
                    }
                    let py = mapPhaseY(data.phaseDeg[idx])
                    if phaseRect.contains(CGPoint(x: sx, y: py)) {
                        let dot = Path(ellipseIn: CGRect(x: sx - 3.5, y: py - 3.5, width: 7, height: 7))
                        context.fill(dot, with: .color(ScalarBrand.inkSecondary))
                        context.stroke(dot, with: .color(ScalarBrand.surface), lineWidth: 1.4)
                    }
                }
            }
        }
    }

    // MARK: - Pole-Zero Map Renderer (s-plane)

    private struct PoleZeroBounds {
        let plotRect: CGRect
        let reMin: Double
        let reMax: Double
        let imMin: Double
        let imMax: Double
    }

    private func poleZeroBounds(data: PoleZeroData, size: CGSize) -> PoleZeroBounds {
        let padLeft: CGFloat = compact ? 48 : 56
        let padRight: CGFloat = compact ? 18 : 22
        let padTop: CGFloat = compact ? 14 : 18
        let padBottom: CGFloat = compact ? 26 : 30
        let plotRect = CGRect(
            x: padLeft,
            y: padTop,
            width: max(20, size.width - padLeft - padRight),
            height: max(20, size.height - padTop - padBottom)
        )

        let allPts = data.poles + data.zeros
        let maxCoord = max(
            allPts.map { max(abs($0.re), abs($0.im)) }.max() ?? 1.0,
            1.0
        )
        let baseSpan = (maxCoord * 1.4) / Double(zoomScale)
        // Preserve 1:1 geometric aspect ratio on the s-plane so constant-ωn circles remain circular
        let aspect = Double(plotRect.width / max(plotRect.height, 1.0))
        let reSpan = aspect >= 1.0 ? baseSpan * aspect : baseSpan
        let imSpan = aspect >= 1.0 ? baseSpan : baseSpan / max(aspect, 0.1)
        let reShift = -Double(panOffset.width / plotRect.width) * (reSpan * 2)
        let imShift = Double(panOffset.height / plotRect.height) * (imSpan * 2)

        return PoleZeroBounds(
            plotRect: plotRect,
            reMin: -reSpan + reShift,
            reMax: reSpan + reShift,
            imMin: -imSpan + imShift,
            imMax: imSpan + imShift
        )
    }

    private func poleZeroCanvas(_ data: PoleZeroData) -> some View {
        Canvas { context, size in
            let b = poleZeroBounds(data: data, size: size)
            let plotRect = b.plotRect
            let reMin = b.reMin
            let reMax = b.reMax
            let imMin = b.imMin
            let imMax = b.imMax

            func mapRe(_ re: Double) -> CGFloat {
                plotRect.minX + CGFloat((re - reMin) / (reMax - reMin)) * plotRect.width
            }
            func mapIm(_ im: Double) -> CGFloat {
                plotRect.maxY - CGFloat((im - imMin) / (imMax - imMin)) * plotRect.height
            }

            // Whisper-quiet green stability region in Left Half-Plane (Re(s) < 0)
            let zeroX = min(max(mapRe(0), plotRect.minX), plotRect.maxX)
            if zeroX > plotRect.minX {
                let lhp = CGRect(x: plotRect.minX, y: plotRect.minY, width: zeroX - plotRect.minX, height: plotRect.height)
                context.fill(Path(lhp), with: .color(.green.opacity(0.045)))
            }

            // Grid
            let gridColor = Color.primary.opacity(0.055)
            let labelColor = Color.secondary.opacity(0.75)
            var lastReLabelX: CGFloat = -.greatestFiniteMagnitude
            for tx in niceTicks(min: reMin, max: reMax, count: 5) {
                let px = mapRe(tx)
                var p = Path()
                p.move(to: CGPoint(x: px, y: plotRect.minY))
                p.addLine(to: CGPoint(x: px, y: plotRect.maxY))
                context.stroke(p, with: .color(gridColor), lineWidth: 0.5)
                let clampedX = min(max(px, plotRect.minX + 10), size.width - 16)
                if clampedX - lastReLabelX >= 34 {
                    context.draw(
                        Text(formatTick(tx)).font(.system(size: 9)).monospacedDigit().foregroundStyle(labelColor),
                        at: CGPoint(x: clampedX, y: plotRect.maxY + 13),
                        anchor: .center
                    )
                    lastReLabelX = clampedX
                }
            }
            let imagSuffix = ScalarSettings.shared.imagUnit.rawValue
            for ty in niceTicks(min: imMin, max: imMax, count: 5) {
                let py = mapIm(ty)
                var p = Path()
                p.move(to: CGPoint(x: plotRect.minX, y: py))
                p.addLine(to: CGPoint(x: plotRect.maxX, y: py))
                context.stroke(p, with: .color(gridColor), lineWidth: 0.5)
                context.draw(
                    Text("\(formatTick(ty))\(imagSuffix)").font(.system(size: 9)).monospacedDigit().foregroundStyle(labelColor),
                    at: CGPoint(x: plotRect.minX - 8, y: py),
                    anchor: .trailing
                )
            }

            // Real & Imaginary axes
            if imMin <= 0 && imMax >= 0 {
                let py = mapIm(0)
                var axis = Path()
                axis.move(to: CGPoint(x: plotRect.minX, y: py))
                axis.addLine(to: CGPoint(x: plotRect.maxX, y: py))
                context.stroke(axis, with: .color(Color.primary.opacity(0.22)), lineWidth: 1.0)
            }
            if reMin <= 0 && reMax >= 0 {
                let px = mapRe(0)
                var axis = Path()
                axis.move(to: CGPoint(x: px, y: plotRect.minY))
                axis.addLine(to: CGPoint(x: px, y: plotRect.maxY))
                context.stroke(axis, with: .color(Color.primary.opacity(0.28)), lineWidth: 1.1)
            }

            // Poles (× in ink) & Zeros (○ in molten orange): the marks, not the hue, tell them apart
            context.drawLayer { layer in
                layer.clip(to: Path(plotRect))
                for pole in data.poles {
                    let pt = CGPoint(x: mapRe(pole.re), y: mapIm(pole.im))
                    var cross = Path()
                    cross.move(to: CGPoint(x: pt.x - 5, y: pt.y - 5))
                    cross.addLine(to: CGPoint(x: pt.x + 5, y: pt.y + 5))
                    cross.move(to: CGPoint(x: pt.x + 5, y: pt.y - 5))
                    cross.addLine(to: CGPoint(x: pt.x - 5, y: pt.y + 5))
                    layer.stroke(cross, with: .color(ScalarBrand.ink), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                }
                for zero in data.zeros {
                    let pt = CGPoint(x: mapRe(zero.re), y: mapIm(zero.im))
                    let circle = Path(ellipseIn: CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10))
                    layer.stroke(circle, with: .color(ScalarBrand.accent), lineWidth: 2.0)
                }
            }
        }
    }

    // MARK: - Formatting Helpers

    private func niceTicks(min: Double, max: Double, count: Int) -> [Double] {
        guard max > min, count > 1 else { return [] }
        let rawStep = (max - min) / Double(count)
        let exp = pow(10.0, floor(log10(rawStep)))
        let frac = rawStep / exp
        let niceFrac: Double
        if frac < 1.5 { niceFrac = 1 }
        else if frac < 3.0 { niceFrac = 2 }
        else if frac < 7.0 { niceFrac = 5 }
        else { niceFrac = 10 }
        let step = niceFrac * exp
        let start = ceil(min / step) * step
        var ticks: [Double] = []
        var v = start
        var safety = 0
        while v <= max + step * 1e-6 && safety < 40 {
            ticks.append(abs(v) < step * 1e-9 ? 0 : v)
            v += step
            safety += 1
        }
        return ticks
    }

    private func formatTick(_ value: Double) -> String {
        if value == 0 { return "0" }
        let absV = abs(value)
        if absV >= 1e4 || absV < 1e-2 {
            return String(format: "%.1e", value)
        }
        if abs(value.rounded() - value) < 1e-6 {
            return String(format: "%.0f", value)
        }
        return String(format: "%.2g", value)
    }

    private func formatReadout(_ value: Double) -> String {
        if abs(value) < 1e-12 { return "0" }
        if abs(value) >= 1e5 || abs(value) < 1e-3 {
            return String(format: "%.3e", value)
        }
        return String(format: "%.4g", value)
    }

    private func formatFreqTick(_ hz: Double) -> String {
        if hz >= 1e9 { return String(format: "%.3gG", hz / 1e9) }
        if hz >= 1e6 { return String(format: "%.3gM", hz / 1e6) }
        if hz >= 1e3 { return String(format: "%.3gk", hz / 1e3) }
        return String(format: "%.3gHz", hz)
    }

    private func formatComplex(re: Double, im: Double) -> String {
        if abs(im) < 1e-9 { return formatReadout(re) }
        let sign = im >= 0 ? "+" : "−"
        let u = ScalarSettings.shared.imagUnit.rawValue
        return "\(formatReadout(re)) \(sign) \(formatReadout(abs(im)))\(u)"
    }
}

// MARK: - AppKit Scroll-Wheel Overlay for Smooth Zoom

private struct ScrollWheelOverlay: NSViewRepresentable {
    var onScroll: (CGFloat, Bool) -> Void

    func makeNSView(context: Context) -> ScrollCaptureNSView {
        let view = ScrollCaptureNSView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ nsView: ScrollCaptureNSView, context: Context) {
        nsView.onScroll = onScroll
    }

    final class ScrollCaptureNSView: NSView {
        var onScroll: ((CGFloat, Bool) -> Void)?

        override func scrollWheel(with event: NSEvent) {
            if abs(event.scrollingDeltaY) > 0.01 {
                onScroll?(event.scrollingDeltaY, event.hasPreciseScrollingDeltas)
            } else {
                super.scrollWheel(with: event)
            }
        }
    }
}
