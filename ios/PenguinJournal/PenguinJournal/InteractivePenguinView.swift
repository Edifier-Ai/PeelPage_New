import PenguinCore
import SwiftUI
import UIKit

// MARK: - InteractivePenguinView

/// Tactile interactive wrapper around `PenguinRigView` supporting:
/// - Tap poke -> `happyBounce` + floating hand-drawn hearts/sparkles + speech pulse
/// - Long-press / rubbing drag -> continuous `pettedBliss` + gentle periodic purr haptics
/// - Lift-and-drag (`allowDrag`) -> `draggedDangle` with spring scarf trail + landing squash impulse
/// - Autonomous Cottage Stroll (`allowWander`) -> idle <-> walking stroll across rug bounds
/// - Live finger gaze tracking (`head` & `eyes` smoothly follow touch coordinates)
struct InteractivePenguinView: View {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var baseState: PenguinAnimState = .idle
    var fullnessTier: PenguinFullnessTier = .cozy
    var outfitSlots: [String: String] = [:]
    var stage: PenguinGrowthStage = .explorer
    var size: CGFloat = 148
    var animated: Bool = true
    var allowDrag: Bool = false
    var allowWander: Bool = false
    var wanderRange: CGFloat = 52
    var speechBubble: String? = nil
    var showGroundShadow: Bool = true
    var showDieCutOutline: Bool = false
    var propOverride: PenguinRigPropOverride? = nil
    var onTap: (() -> Void)? = nil
    var onPetTick: (() -> Void)? = nil
    var onDrop: (() -> Void)? = nil

    // Interaction state
    @State private var interactionState: PenguinAnimState? = nil
    @State private var gazeTarget: CGPoint? = nil
    @State private var dragOffset: CGSize = .zero
    @State private var isLifted: Bool = false
    @State private var isRubbing: Bool = false
    @State private var lastDragLocation: CGPoint? = nil
    @State private var horizontalAccel: Double = 0
    @State private var verticalAccel: Double = 0
    @State private var impulseToken: Int = 0
    @State private var squashImpulse: Double = -1.6
    @State private var tapResetTask: Task<Void, Never>? = nil
    @State private var lastPurrHaptic: Date = .distantPast
    @State private var lastHeartSpawn: Date = .distantPast
    @State private var lastChirpSFX: Date = .distantPast
    @State private var particles: [PenguinFloatingParticle] = []

    // Autonomous cottage stroll & smooth turn-around hop state
    @State private var wanderOffsetX: CGFloat = 0
    @State private var turnHopY: CGFloat = 0
    @State private var wanderState: PenguinAnimState? = nil
    @State private var facingLeft: Bool = false
    @State private var turnScaleX: CGFloat = 1.0
    @State private var wanderStepSeed: UInt64 = 0x5049_5057

    init(
        baseState: PenguinAnimState = .idle,
        fullnessTier: PenguinFullnessTier = .cozy,
        outfitSlots: [String: String] = [:],
        stage: PenguinGrowthStage = .explorer,
        size: CGFloat = 148,
        animated: Bool = true,
        allowDrag: Bool = false,
        allowWander: Bool = false,
        wanderRange: CGFloat = 52,
        speechBubble: String? = nil,
        showGroundShadow: Bool = true,
        showDieCutOutline: Bool = false,
        propOverride: PenguinRigPropOverride? = nil,
        onTap: (() -> Void)? = nil,
        onPetTick: (() -> Void)? = nil,
        onDrop: (() -> Void)? = nil
    ) {
        self.baseState = baseState
        self.fullnessTier = fullnessTier
        self.outfitSlots = outfitSlots
        self.stage = stage
        self.size = size
        self.animated = animated
        self.allowDrag = allowDrag
        self.allowWander = allowWander
        self.wanderRange = wanderRange
        self.speechBubble = speechBubble
        self.showGroundShadow = showGroundShadow
        self.showDieCutOutline = showDieCutOutline
        self.propOverride = propOverride
        self.onTap = onTap
        self.onPetTick = onPetTick
        self.onDrop = onDrop
    }

    init(
        penguinState: PenguinState,
        baseState: PenguinAnimState? = nil,
        size: CGFloat = 148,
        animated: Bool = true,
        allowDrag: Bool = false,
        allowWander: Bool = false,
        wanderRange: CGFloat = 52,
        speechBubble: String? = nil,
        showGroundShadow: Bool = true,
        propOverride: PenguinRigPropOverride? = nil,
        onTap: (() -> Void)? = nil,
        onPetTick: (() -> Void)? = nil,
        onDrop: (() -> Void)? = nil
    ) {
        let level = PenguinLeveling.level(forXP: penguinState.affectionXP)
        let resolvedStage = PenguinLeveling.stage(forLevel: level)
        let mood = PenguinCare.effectiveMood(state: penguinState)
        self.baseState = baseState ?? PenguinAnimState.from(mood: mood)
        self.fullnessTier = PenguinCare.effectiveFullnessTier(state: penguinState)
        self.outfitSlots = penguinState.outfit
        self.stage = resolvedStage
        self.size = size
        self.animated = animated
        self.allowDrag = allowDrag
        self.allowWander = allowWander
        self.wanderRange = wanderRange
        self.speechBubble = speechBubble
        self.showGroundShadow = showGroundShadow
        self.showDieCutOutline = false
        self.propOverride = propOverride
        self.onTap = onTap
        self.onPetTick = onPetTick
        self.onDrop = onDrop
    }

    private var quietMode: Bool {
        app?.penguin.state.quietMode ?? false
    }

    private var motionDisabled: Bool {
        !animated || reduceMotion || quietMode
    }

    private var effectiveState: PenguinAnimState {
        interactionState ?? wanderState ?? baseState
    }

    private var isActivelyMovingOrInteracting: Bool {
        isLifted
            || isRubbing
            || interactionState != nil
            || wanderState != nil
            || gazeTarget != nil
            || !particles.isEmpty
    }

    private var canWanderNow: Bool {
        animated && allowWander && !motionDisabled && baseState == .idle
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Ground shadow remains anchored on rug when lifted!
            if showGroundShadow && isLifted {
                let liftProgress = min(1.0, max(0.0, -dragOffset.height / max(60, size * 0.8)))
                Ellipse()
                    .fill(Palette.shadow.opacity(0.16 * (1.0 - liftProgress * 0.45)))
                    .frame(
                        width: size * 0.52 * (1.0 - liftProgress * 0.35),
                        height: size * 0.11 * (1.0 - liftProgress * 0.25)
                    )
                    .blur(radius: 2 + liftProgress * 2.5)
                    .offset(x: wanderOffsetX + dragOffset.width, y: size * 0.86)
                    .allowsHitTesting(false)
            }

            // Main skeletal penguin rig
            PenguinRigView(
                state: effectiveState,
                outfitSlots: outfitSlots,
                stage: stage,
                size: size,
                gazeTarget: gazeTarget,
                isInteractive: true,
                isUserInteracting: isActivelyMovingOrInteracting,
                animated: animated,
                facingLeft: facingLeft,
                turnScaleX: turnScaleX,
                showGroundShadow: showGroundShadow && !isLifted,
                showDieCutOutline: showDieCutOutline,
                impulseToken: impulseToken,
                squashImpulse: squashImpulse,
                horizontalAccel: horizontalAccel,
                verticalAccel: verticalAccel,
                propOverride: propOverride
            )
            .offset(
                x: wanderOffsetX + dragOffset.width,
                y: dragOffset.height + turnHopY
            )
            .frame(minWidth: max(44, size), minHeight: max(44, size))
            .contentShape(Rectangle())
            .gesture(tactileGesture)
            .onTapGesture {
                handleTapPoke()
            }

            // Floating hand-drawn hearts & sparkles
            ForEach(particles) { particle in
                PenguinParticleView(particle: particle)
                    .offset(
                        x: wanderOffsetX + dragOffset.width + particle.offsetX,
                        y: dragOffset.height + particle.offsetY
                    )
                    .allowsHitTesting(false)
            }

            // Optional storybook speech bubble above Pip
            if let bubble = speechBubble, !bubble.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                PenguinStorySpeechBubble(text: bubble)
                    .offset(
                        x: wanderOffsetX + dragOffset.width,
                        y: dragOffset.height - size * 0.34
                    )
                    .transition(.scale(scale: 0.88, anchor: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .task(id: canWanderNow) {
            guard canWanderNow else {
                wanderState = nil
                return
            }
            await runAutonomousCottageStroll()
        }
        .task(id: "\(motionDisabled)-\(fullnessTier.rawValue)") {
            guard !motionDisabled else { return }
            guard fullnessTier == .hungry || fullnessTier == .energized else { return }
            while !Task.isCancelled {
                let waitMs = fullnessTier == .energized ? 3100 : 3500
                try? await Task.sleep(for: .milliseconds(waitMs))
                guard !Task.isCancelled, !isLifted, !isRubbing else { continue }
                if fullnessTier == .hungry {
                    spawnSpecificParticle(.fishThought)
                } else if fullnessTier == .energized {
                    spawnSpecificParticle(.sparkle)
                }
            }
        }
        .onDisappear {
            tapResetTask?.cancel()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app?.penguin.displayName ?? "Pip")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            handleTapPoke()
        }
    }

    // MARK: - Unified Tactile Gesture (Gaze + Rubbing Pet + Lift & Drag)

    private var tactileGesture: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { value in
                let center = CGPoint(x: size * 0.5, y: size * 0.5)
                let normX = min(1.0, max(-1.0, (value.location.x - center.x) / max(1, size * 0.55)))
                let normY = min(1.0, max(-1.0, (value.location.y - center.y) / max(1, size * 0.55)))
                gazeTarget = CGPoint(x: normX, y: normY)

                let dx: CGFloat
                let dy: CGFloat
                if let prev = lastDragLocation {
                    dx = value.location.x - prev.x
                    dy = value.location.y - prev.y
                } else {
                    dx = 0
                    dy = 0
                }
                lastDragLocation = value.location

                let liftedUp = allowDrag && (isLifted || value.translation.height < -24 || hypot(value.translation.width, value.translation.height) > 54)

                if liftedUp {
                    if !isLifted {
                        isLifted = true
                        isRubbing = false
                        interactionState = .draggedDangle
                        fireSoftHaptic(intensity: 0.65)
                    }
                    let maxX = max(72, wanderRange + 48)
                    let clampedW = min(maxX, max(-maxX, value.translation.width))
                    let clampedH = min(36, max(-110, value.translation.height))
                    dragOffset = CGSize(width: clampedW, height: clampedH)
                    horizontalAccel = Double(min(3.5, max(-3.5, dx * 0.25)))
                    verticalAccel = Double(min(2.5, max(-2.5, dy * 0.2)))
                } else {
                    // Rubbing / petting gesture across Pip's head & belly
                    let now = Date()
                    if !isRubbing {
                        isRubbing = true
                        interactionState = .pettedBliss
                        squashImpulse = -1.1
                        impulseToken += 1
                        if !motionDisabled && now.timeIntervalSince(lastChirpSFX) >= 0.75 {
                            lastChirpSFX = now
                            SoundPlayer.shared.playSFX(.penguinChirp, quietMode: quietMode)
                        }
                    } else if !motionDisabled && now.timeIntervalSince(lastChirpSFX) >= 1.35 {
                        lastChirpSFX = now
                        SoundPlayer.shared.playSFX(.penguinChirp, quietMode: quietMode)
                    }
                    horizontalAccel = Double(min(1.5, max(-1.5, dx * 0.12)))
                    if now.timeIntervalSince(lastPurrHaptic) >= 0.26 {
                        lastPurrHaptic = now
                        PeelHaptics.petPurr(quietMode: quietMode)
                        onPetTick?()
                    }
                    if now.timeIntervalSince(lastHeartSpawn) >= 0.34 {
                        lastHeartSpawn = now
                        spawnParticles(count: stage == .chick ? 1 : 2, includeSparkle: stage != .chick)
                    }
                }
            }
            .onEnded { _ in
                lastDragLocation = nil
                gazeTarget = nil
                horizontalAccel = 0
                verticalAccel = 0

                if isLifted {
                    isLifted = false
                    let dropAnim = PeelMotion.animation(PeelMotion.bouncy, reduceMotion: reduceMotion, quietMode: quietMode)
                    withAnimation(dropAnim) {
                        dragOffset = .zero
                    }
                    interactionState = nil
                    squashImpulse = -2.4
                    impulseToken += 1
                    PeelHaptics.soft(intensity: 0.8, quietMode: quietMode)
                    spawnParticles(count: 2, includeSparkle: true)
                    onDrop?()
                } else if isRubbing {
                    isRubbing = false
                    scheduleInteractionReset(after: 0.45)
                }
            }
    }

    // MARK: - Tap Poke Reaction

    private func handleTapPoke() {
        tapResetTask?.cancel()
        if fullnessTier == .hungry || baseState == .hungryPlead {
            interactionState = .hungryPlead
            squashImpulse = 0.85
            impulseToken += 1
            fireSoftHaptic(intensity: 0.48)
            spawnSpecificParticle(.fishThought)
            onTap?()
            scheduleInteractionReset(after: 0.9)
            return
        }
        interactionState = .happyBounce
        squashImpulse = -1.9
        impulseToken += 1
        fireSoftHaptic(intensity: 0.7)
        if !motionDisabled {
            let now = Date()
            if now.timeIntervalSince(lastChirpSFX) >= 0.28 {
                lastChirpSFX = now
                SoundPlayer.shared.playSFX(.penguinChirp, quietMode: quietMode)
            }
        }
        spawnParticles(count: 3, includeSparkle: true)
        onTap?()
        scheduleInteractionReset(after: 0.95)
    }

    private func scheduleInteractionReset(after seconds: Double) {
        tapResetTask?.cancel()
        tapResetTask = Task {
            try? await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
            guard !Task.isCancelled else { return }
            if !isLifted && !isRubbing {
                interactionState = nil
            }
        }
    }

    // MARK: - Autonomous Cottage Stroll

    @MainActor
    private func runAutonomousCottageStroll() async {
        while !Task.isCancelled && canWanderNow {
            // Pause gently in idle (3.2–5.6s)
            let idleDelayMs = Int(3200 + nextUnitDouble() * 2400)
            try? await Task.sleep(for: .milliseconds(idleDelayMs))
            guard !Task.isCancelled && canWanderNow else { break }

            // Yield while user is actively interacting
            if interactionState != nil || isLifted || isRubbing {
                continue
            }

            // Occasionally give a sweet friendly wave before strolling
            if nextUnitDouble() < 0.25 {
                wanderState = .waving
                try? await Task.sleep(for: .milliseconds(1350))
                guard !Task.isCancelled && canWanderNow else { break }
                if interactionState == nil { wanderState = nil }
                try? await Task.sleep(for: .milliseconds(800))
                guard !Task.isCancelled && canWanderNow else { break }
            }

            if interactionState != nil || isLifted || isRubbing {
                continue
            }

            // Pick a new spot on the rug at least 22pt away
            let clampedRange = max(18, wanderRange)
            var candidate = CGFloat(nextUnitDouble() * 2.0 - 1.0) * clampedRange
            if abs(candidate - wanderOffsetX) < 22 {
                candidate = wanderOffsetX >= 0 ? -clampedRange * 0.72 : clampedRange * 0.72
            }

            let distance = abs(candidate - wanderOffsetX)
            let duration = max(0.95, min(2.6, Double(distance / 32.0)))
            let movingLeft = candidate < wanderOffsetX

            // Cute cushioned turn-around hop instead of a jarring 1-frame mirror snap!
            if movingLeft != facingLeft {
                facingLeft = movingLeft
                squashImpulse = -0.95
                impulseToken += 1
                withAnimation(.easeOut(duration: 0.11)) {
                    turnHopY = -7
                }
                withAnimation(.spring(response: 0.25, dampingFraction: 0.74)) {
                    turnScaleX = movingLeft ? -1.0 : 1.0
                }
                try? await Task.sleep(for: .milliseconds(115))
                guard !Task.isCancelled else { break }
                withAnimation(.spring(response: 0.20, dampingFraction: 0.68)) {
                    turnHopY = 0
                }
                try? await Task.sleep(for: .milliseconds(90))
                guard !Task.isCancelled && canWanderNow else { break }
            }

            wanderState = .walking
            horizontalAccel = movingLeft ? -0.75 : 0.75

            withAnimation(.linear(duration: duration)) {
                wanderOffsetX = candidate
            }

            try? await Task.sleep(for: .milliseconds(Int(duration * 1000)))
            guard !Task.isCancelled else { break }

            horizontalAccel = 0
            wanderState = nil
            if interactionState == nil {
                squashImpulse = -0.65
                impulseToken += 1
            }
        }
    }

    private func nextUnitDouble() -> Double {
        wanderStepSeed &+= 0x9E37_79B9_7F4A_7C15
        var z = wanderStepSeed
        z = (z ^ (z &>> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z &>> 27)) &* 0x94D0_49BB_1331_11EB
        z = z ^ (z &>> 31)
        return Double(z & 0xFFFF_FFFF) / Double(UInt32.max)
    }

    // MARK: - Floating Hand-Drawn Particles & Haptics

    private func spawnParticles(count: Int, includeSparkle: Bool) {
        guard !reduceMotion && !quietMode else { return }
        let baseY = size * 0.12
        for i in 0..<count {
            let spread = CGFloat.random(in: -size * 0.28 ... size * 0.28)
            let kind: PenguinParticleKind = (includeSparkle && i % 2 == 1) ? .sparkle : .heart
            let particle = PenguinFloatingParticle(
                kind: kind,
                offsetX: spread,
                offsetY: baseY - CGFloat(i) * 8,
                swayX: (i.isMultiple(of: 2) ? 1 : -1) * CGFloat.random(in: 7...14),
                scale: CGFloat.random(in: 0.84...1.16),
                tiltDeg: Double.random(in: -14...14)
            )
            particles.append(particle)
            let id = particle.id
            Task {
                try? await Task.sleep(for: .milliseconds(1120))
                particles.removeAll { $0.id == id }
            }
        }
    }

    private func spawnSpecificParticle(_ kind: PenguinParticleKind) {
        guard !motionDisabled else { return }
        let particle = PenguinFloatingParticle(
            kind: kind,
            offsetX: CGFloat.random(in: -22...22),
            offsetY: size * 0.14,
            swayX: (Bool.random() ? 1 : -1) * CGFloat.random(in: 6...12),
            scale: CGFloat.random(in: 0.90...1.10),
            tiltDeg: Double.random(in: -10...10)
        )
        particles.append(particle)
        let id = particle.id
        Task {
            try? await Task.sleep(for: .milliseconds(1250))
            particles.removeAll { $0.id == id }
        }
    }

    private func fireSoftHaptic(intensity: CGFloat) {
        PeelHaptics.soft(intensity: intensity, quietMode: quietMode)
    }
}

// MARK: - Hand-Drawn Floating Particles

private enum PenguinParticleKind {
    case heart
    case sparkle
    case fishThought
}

private struct PenguinFloatingParticle: Identifiable {
    let id = UUID()
    let kind: PenguinParticleKind
    let offsetX: CGFloat
    let offsetY: CGFloat
    let swayX: CGFloat
    let scale: CGFloat
    let tiltDeg: Double
}

private struct PenguinParticleView: View {
    let particle: PenguinFloatingParticle
    @State private var risen = false
    @State private var swayed = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Palette.paperCream.opacity(0.84))
                .overlay(
                    Circle()
                        .strokeBorder(
                            (particle.kind == .heart ? Palette.coral : Palette.fish).opacity(0.38),
                            lineWidth: 0.9
                        )
                )
                .frame(width: 26, height: 26)
                .shadow(color: Palette.shadow.opacity(0.12), radius: 2.5, x: 0, y: 1.5)

            switch particle.kind {
            case .heart:
                if let heartImg = UIImage(named: "stk_deco_coral_heart") {
                    Image(uiImage: heartImg)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 19, height: 19)
                } else {
                    HandDrawnHeartShape()
                        .fill(Palette.coral)
                        .overlay(
                            HandDrawnHeartShape()
                                .stroke(Palette.stickerWhite, lineWidth: 1.5)
                        )
                        .frame(width: 15, height: 14)
                }
            case .sparkle:
                if let starImg = UIImage(named: "stk_deco_gold_star") {
                    Image(uiImage: starImg)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 19, height: 19)
                } else {
                    HandDrawnSparkleShape()
                        .fill(Palette.fish)
                        .overlay(
                            HandDrawnSparkleShape()
                                .stroke(Palette.stickerWhite, lineWidth: 1.2)
                        )
                        .frame(width: 14, height: 14)
                }
            case .fishThought:
                if let fishImg = UIImage(named: "stk_food_dried_fish") ?? UIImage(named: UIStickerAsset.badgeFishCoin.rawValue) {
                    Image(uiImage: fishImg)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 18, height: 18)
                } else {
                    Image(systemName: "fish.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Palette.coral)
                }
            }
        }
        .scaleEffect(risen ? particle.scale : 0.38)
        .rotationEffect(.degrees(particle.tiltDeg + (swayed ? 10 : -8)))
        .offset(x: swayed ? particle.swayX : -particle.swayX * 0.3, y: risen ? -48 : 0)
        .opacity(risen ? 0.0 : 0.96)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.52).repeatCount(2, autoreverses: true)) {
                swayed = true
            }
            withAnimation(.easeOut(duration: 1.05)) {
                risen = true
            }
        }
    }
}

private struct HandDrawnHeartShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width
        let h = rect.height
        p.move(to: CGPoint(x: w * 0.5, y: h * 0.94))
        p.addCurve(
            to: CGPoint(x: w * 0.04, y: h * 0.34),
            control1: CGPoint(x: w * 0.16, y: h * 0.72),
            control2: CGPoint(x: w * 0.02, y: h * 0.52)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.5, y: h * 0.24),
            control1: CGPoint(x: w * 0.06, y: h * 0.06),
            control2: CGPoint(x: w * 0.42, y: h * 0.04)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.96, y: h * 0.34),
            control1: CGPoint(x: w * 0.58, y: h * 0.04),
            control2: CGPoint(x: w * 0.94, y: h * 0.06)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.5, y: h * 0.94),
            control1: CGPoint(x: w * 0.98, y: h * 0.52),
            control2: CGPoint(x: w * 0.84, y: h * 0.72)
        )
        p.closeSubpath()
        return p
    }
}

private struct HandDrawnSparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let cx = rect.midX
        let cy = rect.midY
        let rx = rect.width * 0.5
        let ry = rect.height * 0.5
        let inner = min(rx, ry) * 0.24
        p.move(to: CGPoint(x: cx, y: cy - ry))
        p.addQuadCurve(to: CGPoint(x: cx + rx, y: cy), control: CGPoint(x: cx + inner, y: cy - inner))
        p.addQuadCurve(to: CGPoint(x: cx, y: cy + ry), control: CGPoint(x: cx + inner, y: cy + inner))
        p.addQuadCurve(to: CGPoint(x: cx - rx, y: cy), control: CGPoint(x: cx - inner, y: cy + inner))
        p.addQuadCurve(to: CGPoint(x: cx, y: cy - ry), control: CGPoint(x: cx - inner, y: cy - inner))
        p.closeSubpath()
        return p
    }
}

// MARK: - Storybook Speech Bubble

struct PenguinStorySpeechBubble: View {
    let text: String

    var body: some View {
        VStack(spacing: 0) {
            Text(text)
                .font(PeelTypography.bubbleText)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(Palette.paperCream.opacity(0.97), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Palette.ink.opacity(0.55), lineWidth: 1.2)
                )
            BubbleTailShape()
                .fill(Palette.paperCream.opacity(0.97))
                .overlay(BubbleTailShape().stroke(Palette.ink.opacity(0.55), lineWidth: 1.2))
                .frame(width: 12, height: 7)
                .offset(y: -1.5)
        }
        .shadow(color: Palette.shadow.opacity(0.10), radius: 5, y: 2)
    }
}

private struct BubbleTailShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.midX - 2, y: rect.maxY),
            control: CGPoint(x: rect.minX + 2, y: rect.midY)
        )
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - 1, y: rect.midY)
        )
        return p
    }
}
