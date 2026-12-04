import PenguinCore
import SwiftUI
import UIKit

// MARK: - Future Rive / External Skeletal Adapter Protocol

/// Drop-in adapter hook for a future `.riv` Rive state machine or external 2D rig renderer.
@MainActor
protocol ExternalPenguinRigAdapter {
    var isAvailable: Bool { get }
    func makeView(
        state: PenguinAnimState,
        outfitSlots: [String: String],
        stage: PenguinGrowthStage,
        size: CGFloat,
        gazeTarget: CGPoint?,
        facingLeft: Bool
    ) -> AnyView
}

@MainActor
final class PenguinRigAdapterRegistry {
    static let shared = PenguinRigAdapterRegistry()
    var adapter: (any ExternalPenguinRigAdapter)? = nil
    private init() {}
}

// MARK: - Modular Rig Texture Keys

enum PenguinRigAsset {
    static let torso = "rig_penguin_torso"
    static let body = "rig_penguin_body"
    static let head = "rig_penguin_head"
    static let flipperLeft = "rig_penguin_flipper_l"
    static let flipperRight = "rig_penguin_flipper_r"
    static let foot = "rig_penguin_foot"
    static let scarfNeck = "rig_penguin_scarf_neck"
    static let scarfTail = "rig_penguin_scarf_tail"
    static let apron = "rig_penguin_apron"
    static let crown = "rig_penguin_crown"
    static let pencilPad = "rig_penguin_pencil_pad"
    static let pencil = "rig_penguin_pencil"

    @MainActor
    private static var cache: [String: UIImage] = [:]
    @MainActor
    private static var missingKeys: Set<String> = []

    @MainActor
    static func image(_ name: String) -> UIImage? {
        if let hit = cache[name] { return hit }
        if missingKeys.contains(name) { return nil }
        if let loaded = UIImage(named: name) {
            cache[name] = loaded
            return loaded
        }
        missingKeys.insert(name)
        return nil
    }

    @MainActor
    static var hasModularRigParts: Bool {
        (image(body) != nil && image(head) != nil) || image(torso) != nil
    }
}

// MARK: - Prop Overrides

struct PenguinRigPropOverride: Equatable {
    var headAsset: String? = nil
    var neckAsset: String? = nil
    var bodyAsset: String? = nil
    var handAsset: String? = nil
    var auraAsset: String? = nil
    var useSpringScarf: Bool? = nil

    static let shopkeeper = PenguinRigPropOverride(bodyAsset: PenguinRigAsset.apron, useSpringScarf: false)
    static let royal = PenguinRigPropOverride(headAsset: PenguinRigAsset.crown, useSpringScarf: true)
    static let writing = PenguinRigPropOverride(handAsset: PenguinRigAsset.pencilPad, useSpringScarf: true)
}

// MARK: - Live Rig Simulation Driver (Non-Observed to Avoid SwiftUI Update Loops)

@MainActor
private final class RigSimulationDriver {
    var activeState: PenguinAnimState
    var transitionSnapshot: RigPose? = nil
    var lastEvaluatedRawPose: RigPose? = nil
    var transitionStart: TimeInterval = 0
    let transitionDuration: TimeInterval = 0.30
    var lastTick: TimeInterval? = nil
    var spring = SpringBoneState()
    var lastImpulseToken: Int = 0
    let blinkSeed: UInt64

    init(initialState: PenguinAnimState) {
        self.activeState = initialState
        self.blinkSeed = UInt64.random(in: 1...UInt64.max)
    }

    func evaluateFrame(
        at date: Date,
        targetState: PenguinAnimState,
        gazeTarget: CGPoint?,
        impulseToken: Int,
        squashImpulse: Double,
        horizontalAccel: Double,
        verticalAccel: Double,
        facingLeft: Bool
    ) -> (RigPose, [PenguinBoneID: WorldBoneTransform]) {
        let now = date.timeIntervalSinceReferenceDate
        let dt: Double
        if let last = lastTick {
            dt = max(0, min(0.08, now - last))
        } else {
            dt = 1.0 / 60.0
        }
        lastTick = now

        if targetState != activeState {
            // Capture the exact current blended pose so rapid state switches NEVER snap!
            transitionSnapshot = lastEvaluatedRawPose
                ?? SkeletonClipEvaluator.evaluate(state: activeState, time: now, enableBlink: false, blinkSeed: blinkSeed)
            activeState = targetState
            transitionStart = now
            switch targetState {
            case .happyBounce:
                spring.triggerSquashImpulse(-1.45)
                spring.triggerScarfImpulse(48)
            case .draggedDangle:
                spring.triggerSquashImpulse(1.15)
                spring.triggerScarfImpulse(-55)
            case .pettedBliss:
                spring.triggerSquashImpulse(-0.95)
            case .waving, .shopkeeper:
                spring.triggerScarfImpulse(32)
            default:
                break
            }
        }

        if impulseToken != lastImpulseToken {
            lastImpulseToken = impulseToken
            spring.triggerSquashImpulse(squashImpulse)
            spring.triggerScarfImpulse(facingLeft ? -42 : 42)
        }

        let flippedGazeX = Double(gazeTarget?.x ?? 0) * (facingLeft ? -1.0 : 1.0)
        let gazeY = Double(gazeTarget?.y ?? 0)
        let ambientBreeze = sin(now * 1.35) * 2.4
        let accelX = horizontalAccel * (facingLeft ? -1.0 : 1.0)

        spring.step(
            dt: dt,
            horizontalAccel: accelX,
            verticalAccel: verticalAccel,
            windDeg: ambientBreeze,
            targetGaze: RigPoint(x: flippedGazeX, y: gazeY)
        )

        var pose = SkeletonClipEvaluator.evaluate(
            state: activeState,
            time: now,
            enableBlink: true,
            blinkSeed: blinkSeed
        )

        if transitionStart > 0, let fromPose = transitionSnapshot {
            let elapsed = now - transitionStart
            if elapsed < transitionDuration {
                pose = SkeletonClipEvaluator.blend(
                    from: fromPose,
                    to: pose,
                    progress: elapsed / transitionDuration,
                    eased: true
                )
            } else {
                transitionSnapshot = nil
            }
        }

        lastEvaluatedRawPose = pose
        spring.apply(to: &pose)
        let world = SkeletonFK.evaluateWorldTransforms(for: pose)
        return (pose, world)
    }
}

// MARK: - PenguinRigView

/// 60/120fps SwiftUI 2D Cutout Skeletal Renderer for Pip.
/// Uses modular hand-painted colored-pencil body parts when available in Assets,
/// and seamlessly falls back to hand-painted `stk_penguin_*` textures with full
/// skeletal squash/stretch/bounce/tilt/gaze & socket-parented outfits.
struct PenguinRigView: View {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var state: PenguinAnimState = .idle
    var outfitSlots: [String: String] = [:]
    var stage: PenguinGrowthStage = .explorer
    var size: CGFloat = 140
    var gazeTarget: CGPoint? = nil
    var isInteractive: Bool = true
    var isUserInteracting: Bool = false
    var animated: Bool = true
    var facingLeft: Bool = false
    var turnScaleX: CGFloat = 1.0
    var showGroundShadow: Bool = true
    var showDieCutOutline: Bool = false
    var impulseToken: Int = 0
    var squashImpulse: Double = -1.6
    var horizontalAccel: Double = 0
    var verticalAccel: Double = 0
    var propOverride: PenguinRigPropOverride? = nil

    @State private var driver: RigSimulationDriver
    @State private var highRateBurstActive: Bool = false
    @State private var burstResetTask: Task<Void, Never>? = nil

    init(
        state: PenguinAnimState = .idle,
        outfitSlots: [String: String] = [:],
        stage: PenguinGrowthStage = .explorer,
        size: CGFloat = 140,
        gazeTarget: CGPoint? = nil,
        isInteractive: Bool = true,
        isUserInteracting: Bool = false,
        animated: Bool = true,
        facingLeft: Bool = false,
        turnScaleX: CGFloat? = nil,
        showGroundShadow: Bool = true,
        showDieCutOutline: Bool = false,
        impulseToken: Int = 0,
        squashImpulse: Double = -1.6,
        horizontalAccel: Double = 0,
        verticalAccel: Double = 0,
        propOverride: PenguinRigPropOverride? = nil
    ) {
        self.state = state
        self.outfitSlots = outfitSlots
        self.stage = stage
        self.size = size
        self.gazeTarget = gazeTarget
        self.isInteractive = isInteractive
        self.isUserInteracting = isUserInteracting
        self.animated = animated
        self.facingLeft = facingLeft
        self.turnScaleX = turnScaleX ?? (facingLeft ? -1.0 : 1.0)
        self.showGroundShadow = showGroundShadow
        self.showDieCutOutline = showDieCutOutline
        self.impulseToken = impulseToken
        self.squashImpulse = squashImpulse
        self.horizontalAccel = horizontalAccel
        self.verticalAccel = verticalAccel
        self.propOverride = propOverride
        self._driver = State(initialValue: RigSimulationDriver(initialState: state))
    }

    private var isMotionPaused: Bool {
        let quiet = app?.penguin.state.quietMode ?? false
        return !animated || reduceMotion || quiet
    }

    private var statePrefersFullRate: Bool {
        switch state {
        case .walking, .happyBounce, .draggedDangle, .pettedBliss, .eating, .waving:
            return true
        case .idle, .sleepyNod, .hungryPlead, .writing, .shopkeeper, .royalPose:
            return false
        }
    }

    private var shouldRunFullRate: Bool {
        isUserInteracting
            || highRateBurstActive
            || statePrefersFullRate
            || gazeTarget != nil
            || abs(horizontalAccel) > 0.01
            || abs(verticalAccel) > 0.01
    }

    private func promoteToFullRate(duration: Double = 1.5) {
        guard !isMotionPaused else { return }
        highRateBurstActive = true
        burstResetTask?.cancel()
        burstResetTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(duration * 1000)))
            guard !Task.isCancelled else { return }
            highRateBurstActive = false
        }
    }

    @ViewBuilder
    private func evaluatedRigFrame(at date: Date) -> some View {
        let (pose, world) = driver.evaluateFrame(
            at: date,
            targetState: state,
            gazeTarget: gazeTarget,
            impulseToken: impulseToken,
            squashImpulse: squashImpulse,
            horizontalAccel: horizontalAccel,
            verticalAccel: verticalAccel,
            facingLeft: facingLeft
        )
        rigScene(pose: pose, world: world)
    }

    var body: some View {
        Group {
            if let external = PenguinRigAdapterRegistry.shared.adapter, external.isAvailable {
                external.makeView(
                    state: state,
                    outfitSlots: outfitSlots,
                    stage: stage,
                    size: size,
                    gazeTarget: gazeTarget,
                    facingLeft: facingLeft
                )
            } else if isMotionPaused {
                let staticPose = SkeletonClipEvaluator.staticPose(for: state)
                let staticWorld = SkeletonFK.evaluateWorldTransforms(for: staticPose)
                rigScene(pose: staticPose, world: staticWorld)
            } else if shouldRunFullRate {
                TimelineView(.animation) { timeline in
                    evaluatedRigFrame(at: timeline.date)
                }
            } else {
                TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { timeline in
                    evaluatedRigFrame(at: timeline.date)
                }
            }
        }
        .onChange(of: state) { _, _ in
            promoteToFullRate(duration: 1.5)
        }
        .onChange(of: impulseToken) { _, _ in
            promoteToFullRate(duration: 1.5)
        }
        .onDisappear {
            burstResetTask?.cancel()
        }
    }

    @ViewBuilder
    private func rigScene(pose: RigPose, world: [PenguinBoneID: WorldBoneTransform]) -> some View {
        let baseSide = size * stage.scaleMultiplier

        ZStack {
            // 1. Soft warm ground contact shadow
            if showGroundShadow {
                Ellipse()
                    .fill(Palette.shadow.opacity(0.16))
                    .frame(width: baseSide * 0.56 * pose.shadowScale, height: baseSide * 0.125)
                    .blur(radius: max(1.2, baseSide * 0.018))
                    .offset(y: baseSide * 0.435)
                    .allowsHitTesting(false)
            }

            // 2. Aura socket behind Pip
            if let auraKey = resolvedAssetKey(for: .aura), let auraW = world[.auraSocket] {
                bonePositionedAsset(
                    name: auraKey,
                    label: "aura",
                    tint: Color("glacierSoft"),
                    width: baseSide * 1.06,
                    height: baseSide * 1.06,
                    pivot: .center,
                    world: auraW,
                    baseSide: baseSide
                )
                .opacity(0.92)
            }

            // 3. Assembled penguin rig (modular cutout OR fallback composite)
            Group {
                if PenguinRigAsset.hasModularRigParts {
                    modularCutoutPenguin(pose: pose, world: world, baseSide: baseSide)
                } else {
                    fallbackCompositePenguin(pose: pose, world: world, baseSide: baseSide)
                }
            }
            .scaleEffect(x: turnScaleX, y: 1)
            .modifier(UnifiedDieCutStickerModifier(
                enabled: showDieCutOutline && PenguinRigAsset.hasModularRigParts,
                borderWidth: max(1.4, min(3.0, baseSide * 0.020)),
                shadowRadius: max(2.0, baseSide * 0.024)
            ))
        }
        .frame(width: size, height: size)
        .allowsHitTesting(isInteractive)
    }

    // MARK: - Mode A: Full Modular Baby-Schema Cutout Skeletal Assembly

    private func frontHugOpacity(rotationDeg: Double, isLeft: Bool) -> Double {
        // Smooth crossfade (zero 1-frame z-pop!) when flipper curls inward onto Pip's tummy
        let inwardDeg = isLeft ? -rotationDeg : rotationDeg
        let t = min(1.0, max(0.0, (inwardDeg - 10.0) / 10.0))
        return t * t * (3.0 - 2.0 * t)
    }

    @ViewBuilder
    private func modularCutoutPenguin(
        pose: RigPose,
        world: [PenguinBoneID: WorldBoneTransform],
        baseSide: CGFloat
    ) -> some View {
        let leftFrontAlpha = frontHugOpacity(rotationDeg: pose.transform(for: .leftFlipper).rotationDeg, isLeft: true)
        let rightFrontAlpha = frontHugOpacity(rotationDeg: pose.transform(for: .rightFlipper).rotationDeg, isLeft: false)

        ZStack {
            // 1. Compact cute honey-apricot paws tucked right under the plump lower belly
            if let footImg = PenguinRigAsset.image(PenguinRigAsset.foot) {
                if let lf = world[.leftFoot] {
                    boneSprite(
                        image: footImg,
                        width: baseSide * 0.165,
                        height: baseSide * 0.118,
                        pivot: UnitPoint(x: 0.52, y: 0.34),
                        world: lf,
                        baseSide: baseSide
                    )
                }
                if let rf = world[.rightFoot] {
                    boneSprite(
                        image: footImg,
                        width: baseSide * 0.165,
                        height: baseSide * 0.118,
                        pivot: UnitPoint(x: 0.48, y: 0.34),
                        world: rf,
                        baseSide: baseSide,
                        mirrorX: true
                    )
                }
            }

            // 2. Shoulder-layer flippers (always tucked behind body & head so outer shoulder contours never gap)
            flipperView(isLeft: true, world: world, baseSide: baseSide, frontHugFeather: false)
            flipperView(isLeft: false, world: world, baseSide: baseSide, frontHugFeather: false)

            // 3. Articulated chubby mochi body + independent tilting wide baby-schema head!
            if let bodyImg = PenguinRigAsset.image(PenguinRigAsset.body),
               let headImg = PenguinRigAsset.image(PenguinRigAsset.head) {
                if let torsoW = world[.torso] {
                    boneSprite(
                        image: bodyImg,
                        width: baseSide * 0.72,
                        height: baseSide * 0.58,
                        pivot: UnitPoint(x: 0.5, y: 0.44),
                        world: torsoW,
                        baseSide: baseSide
                    )
                }
                if let headW = world[.head] {
                    boneSprite(
                        image: headImg,
                        width: baseSide * 0.69,
                        height: baseSide * 0.55,
                        pivot: UnitPoint(x: 0.5, y: 0.58),
                        world: headW,
                        baseSide: baseSide
                    )
                }
            } else if let torsoImg = PenguinRigAsset.image(PenguinRigAsset.torso), let torsoW = world[.torso] {
                boneSprite(
                    image: torsoImg,
                    width: baseSide * 0.72,
                    height: baseSide * 0.80,
                    pivot: UnitPoint(x: 0.5, y: 0.54),
                    world: torsoW,
                    baseSide: baseSide
                )
            }

            // 4. Expressive 120fps kawaii colored-pencil face (blush, wide eyes, blink, gaze, plump honey beak)
            PenguinRigFaceLayer(pose: pose, world: world, baseSide: baseSide)

            // 5. Body socket (shopkeeper apron, cable-knit sweater, butter raincoat)
            if let bodyKey = resolvedBodyAssetKey(), let bodyW = world[.bodySocket] {
                let isApron = (bodyKey == PenguinRigAsset.apron)
                bonePositionedAsset(
                    name: bodyKey,
                    label: "body",
                    tint: Color("sageSoft"),
                    width: baseSide * (isApron ? 0.62 : 0.66),
                    height: baseSide * (isApron ? 0.48 : 0.54),
                    pivot: UnitPoint(x: 0.5, y: isApron ? 0.30 : 0.48),
                    world: bodyW,
                    baseSide: baseSide
                )
            }

            // 6. Neck socket & seamless 2-bone spring-physics knitted scarf
            neckAndScarfLayer(world: world, baseSide: baseSide)

            // 7. Writing sketchbook cradled against left tummy (with separate scribbling cedar pencil!)
            let handKey = resolvedHandAssetKey()
            let isPencilPad = (handKey == PenguinRigAsset.pencilPad)
            if isPencilPad, let padImg = PenguinRigAsset.image(PenguinRigAsset.pencilPad), let torsoW = world[.torso] {
                let padWorld = WorldBoneTransform(
                    x: torsoW.x - 0.055,
                    y: torsoW.y + 0.145,
                    rotationDeg: torsoW.rotationDeg - 6.0,
                    scaleX: torsoW.scaleX,
                    scaleY: torsoW.scaleY
                )
                boneSprite(
                    image: padImg,
                    width: baseSide * 0.30,
                    height: baseSide * 0.30,
                    pivot: .center,
                    world: padWorld,
                    baseSide: baseSide
                )
            }

            // 8. Front-hugging flippers (feathered from shoulder into forearm so shoulder cap never draws a seam over body)
            if leftFrontAlpha > 0.01 {
                flipperView(isLeft: true, world: world, baseSide: baseSide, frontHugFeather: true)
                    .opacity(leftFrontAlpha)
            }
            if isPencilPad, let pencilImg = PenguinRigAsset.image(PenguinRigAsset.pencil), let handW = world[.handSocket] {
                boneSprite(
                    image: pencilImg,
                    width: baseSide * 0.24,
                    height: baseSide * 0.24,
                    pivot: UnitPoint(x: 0.35, y: 0.65),
                    world: handW,
                    baseSide: baseSide
                )
            }
            if rightFrontAlpha > 0.01 {
                flipperView(isLeft: false, world: world, baseSide: baseSide, frontHugFeather: true)
                    .opacity(rightFrontAlpha)
            }

            // 9. Handheld socket prop (starlight lantern, sketch pencil, etc.)
            if !isPencilPad, let key = handKey, let handW = world[.handSocket] {
                bonePositionedAsset(
                    name: key,
                    label: "hand",
                    tint: Color("butterSoft"),
                    width: baseSide * 0.30,
                    height: baseSide * 0.30,
                    pivot: .center,
                    world: handW,
                    baseSide: baseSide
                )
            }

            // 10. Head socket (royal crown, lavender bow, winter knit beanie)
            if let headKey = resolvedHeadAssetKey(), let headSockW = world[.headSocket] {
                let isCrown = (headKey == PenguinRigAsset.crown)
                bonePositionedAsset(
                    name: headKey,
                    label: "head",
                    tint: Color("lavenderSoft"),
                    width: baseSide * (isCrown ? 0.30 : 0.44),
                    height: baseSide * (isCrown ? 0.25 : 0.38),
                    pivot: UnitPoint(x: 0.5, y: isCrown ? 0.84 : 0.72),
                    world: headSockW,
                    baseSide: baseSide
                )
            }
        }
    }

    @ViewBuilder
    private func flipperView(
        isLeft: Bool,
        world: [PenguinBoneID: WorldBoneTransform],
        baseSide: CGFloat,
        frontHugFeather: Bool = false
    ) -> some View {
        let assetName = isLeft ? PenguinRigAsset.flipperLeft : PenguinRigAsset.flipperRight
        let bone: PenguinBoneID = isLeft ? .leftFlipper : .rightFlipper
        // Canonical vertical (0° down) flipper sprite anchored cleanly at rounded shoulder cap!
        let pivot = isLeft ? UnitPoint(x: 0.54, y: 0.17) : UnitPoint(x: 0.46, y: 0.17)
        if let img = PenguinRigAsset.image(assetName), let w = world[bone] {
            boneSprite(
                image: img,
                width: baseSide * 0.26,
                height: baseSide * 0.30,
                pivot: pivot,
                world: w,
                baseSide: baseSide,
                shoulderSeamlessFeather: frontHugFeather
            )
        }
    }

    @ViewBuilder
    private func neckAndScarfLayer(
        world: [PenguinBoneID: WorldBoneTransform],
        baseSide: CGFloat
    ) -> some View {
        let wantsSpringScarf = shouldUseSpringScarf()
        let isCoralScarf = outfitSlots[PenguinOutfitSlot.neck.rawValue] == "outfit_neck_scarf"
        if wantsSpringScarf,
           let scarfNeckImg = PenguinRigAsset.image(PenguinRigAsset.scarfNeck),
           let neckW = world[.scarfNeck] {
            // Seamless 2-bone articulated scarf tail with generous 31% overlapping joint (zero gap!)
            if let tailImg = PenguinRigAsset.image(PenguinRigAsset.scarfTail),
               let tail1W = world[.scarfTail1],
               let tail2W = world[.scarfTail2] {
                let tailW = baseSide * 0.165
                let tailH = baseSide * 0.33

                Group {
                    // Upper scarf tail segment (bone 1)
                    boneSprite(
                        image: tailImg,
                        width: tailW,
                        height: tailH,
                        pivot: UnitPoint(x: 0.5, y: 0.10),
                        world: tail1W,
                        baseSide: baseSide,
                        clipTopFraction: 0.0,
                        clipBottomFraction: 0.66
                    )

                    // Lower tasseled scarf tail segment (bone 2 — whip follow-through, seamless overlap!)
                    boneSprite(
                        image: tailImg,
                        width: tailW,
                        height: tailH,
                        pivot: UnitPoint(x: 0.5, y: 0.46),
                        world: tail2W,
                        baseSide: baseSide,
                        clipTopFraction: 0.35,
                        clipBottomFraction: 1.0
                    )
                }
                .hueRotation(.degrees(isCoralScarf ? -95 : 0))
            }

            // Knitted scarf collar wrap
            boneSprite(
                image: scarfNeckImg,
                width: baseSide * 0.60,
                height: baseSide * 0.26,
                pivot: .center,
                world: neckW,
                baseSide: baseSide
            )
            .hueRotation(.degrees(isCoralScarf ? -95 : 0))
        } else if propOverride?.useSpringScarf != false,
                  let neckKey = resolvedAssetKey(for: .neck),
                  let neckW = world[.neckSocket] {
            let collarW = WorldBoneTransform(
                x: neckW.x,
                y: neckW.y + 0.056,
                rotationDeg: neckW.rotationDeg,
                scaleX: neckW.scaleX,
                scaleY: neckW.scaleY
            )
            bonePositionedAsset(
                name: neckKey,
                label: "neck",
                tint: Color("accentCoralSoft"),
                width: baseSide * 0.44,
                height: baseSide * 0.30,
                pivot: .center,
                world: collarW,
                baseSide: baseSide
            )
        }
    }

    // MARK: - Mode B: Graceful Colored-Pencil Composite Fallback

    @ViewBuilder
    private func fallbackCompositePenguin(
        pose: RigPose,
        world: [PenguinBoneID: WorldBoneTransform],
        baseSide: CGFloat
    ) -> some View {
        let rootW = world[.root] ?? WorldBoneTransform(x: 0, y: 0.4, rotationDeg: 0, scaleX: 1, scaleY: 1)
        let torsoW = world[.torso] ?? WorldBoneTransform(x: 0, y: 0.04, rotationDeg: 0, scaleX: 1, scaleY: 1)
        let headW = world[.head] ?? WorldBoneTransform(x: 0, y: -0.14, rotationDeg: 0, scaleX: 1, scaleY: 1)
        let combinedTilt = torsoW.rotationDeg + (headW.rotationDeg - torsoW.rotationDeg) * 0.38
        let rootDeltaY = (rootW.y - PenguinBoneID.root.restOffset.y) * baseSide
        let rootDeltaX = (rootW.x - PenguinBoneID.root.restOffset.x + (world[.pelvis]?.x ?? 0)) * baseSide * 0.5

        ZStack {
            // Existing hand-painted colored-pencil penguin sticker with live skeletal squash/stretch/sway/bounce!
            StickerArtwork(
                name: state.fallbackStickerKey,
                label: app?.penguin.displayName ?? "Pip",
                tint: Color("glacierSoft")
            )
            .frame(width: baseSide, height: baseSide)
            .scaleEffect(x: torsoW.scaleX, y: torsoW.scaleY, anchor: UnitPoint(x: 0.5, y: 0.88))
            .rotationEffect(.degrees(combinedTilt), anchor: UnitPoint(x: 0.5, y: 0.85))
            .offset(x: rootDeltaX, y: rootDeltaY)

            // Live socket-mounted outfits move with Pip's skeleton!
            if let bodyKey = resolvedBodyAssetKey(), let bodyW = world[.bodySocket] {
                bonePositionedAsset(
                    name: bodyKey,
                    label: "body",
                    tint: Color("sageSoft"),
                    width: baseSide * 0.50,
                    height: baseSide * 0.48,
                    pivot: .center,
                    world: bodyW,
                    baseSide: baseSide
                )
            }
            if let neckKey = resolvedAssetKey(for: .neck), let neckW = world[.neckSocket] {
                bonePositionedAsset(
                    name: neckKey,
                    label: "neck",
                    tint: Color("accentCoralSoft"),
                    width: baseSide * 0.44,
                    height: baseSide * 0.38,
                    pivot: .center,
                    world: neckW,
                    baseSide: baseSide
                )
            }
            if let handKey = resolvedHandAssetKey(), let handW = world[.handSocket] {
                bonePositionedAsset(
                    name: handKey,
                    label: "hand",
                    tint: Color("butterSoft"),
                    width: baseSide * 0.34,
                    height: baseSide * 0.34,
                    pivot: .center,
                    world: handW,
                    baseSide: baseSide
                )
            }
            if let headKey = resolvedHeadAssetKey(), let headSockW = world[.headSocket] {
                bonePositionedAsset(
                    name: headKey,
                    label: "head",
                    tint: Color("lavenderSoft"),
                    width: baseSide * 0.40,
                    height: baseSide * 0.36,
                    pivot: UnitPoint(x: 0.5, y: 0.78),
                    world: headSockW,
                    baseSide: baseSide
                )
            }
        }
    }

    // MARK: - Bone Placement Primitives

    @ViewBuilder
    private func boneSprite(
        image: UIImage,
        width: CGFloat,
        height: CGFloat,
        pivot: UnitPoint,
        world: WorldBoneTransform,
        baseSide: CGFloat,
        mirrorX: Bool = false,
        clipTopFraction: CGFloat? = nil,
        clipBottomFraction: CGFloat? = nil,
        shoulderSeamlessFeather: Bool = false
    ) -> some View {
        let wx = CGFloat(world.x) * baseSide
        let wy = CGFloat(world.y) * baseSide
        let offsetX = wx + (0.5 - pivot.x) * width
        let offsetY = wy + (0.5 - pivot.y) * height

        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .scaleEffect(x: mirrorX ? -1 : 1, y: 1)
            .frame(width: width, height: height)
            .mask {
                if shoulderSeamlessFeather {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .clear, location: 0.28),
                            .init(color: .black, location: 0.48),
                            .init(color: .black, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(width: width, height: height)
                } else if let top = clipTopFraction, let bottom = clipBottomFraction {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: height * top)
                        Color.black.frame(height: height * max(0, bottom - top))
                        Spacer(minLength: 0)
                    }
                    .frame(width: width, height: height)
                } else {
                    Rectangle()
                }
            }
            .scaleEffect(x: CGFloat(world.scaleX), y: CGFloat(world.scaleY), anchor: pivot)
            .rotationEffect(.degrees(world.rotationDeg), anchor: pivot)
            .offset(x: offsetX, y: offsetY)
    }

    @ViewBuilder
    private func bonePositionedAsset(
        name: String,
        label: String,
        tint: Color,
        width: CGFloat,
        height: CGFloat,
        pivot: UnitPoint,
        world: WorldBoneTransform,
        baseSide: CGFloat
    ) -> some View {
        let wx = CGFloat(world.x) * baseSide
        let wy = CGFloat(world.y) * baseSide
        let offsetX = wx + (0.5 - pivot.x) * width
        let offsetY = wy + (0.5 - pivot.y) * height

        Group {
            if let local = UIImage(named: name) {
                Image(uiImage: local)
                    .resizable()
                    .scaledToFit()
            } else if app != nil {
                StickerArtwork(name: name, label: label, tint: tint)
            } else {
                EmptyView()
            }
        }
        .frame(width: width, height: height)
        .scaleEffect(x: CGFloat(world.scaleX), y: CGFloat(world.scaleY), anchor: pivot)
        .rotationEffect(.degrees(world.rotationDeg), anchor: pivot)
        .offset(x: offsetX, y: offsetY)
    }

    // MARK: - Outfit & Prop Asset Resolution

    private func resolvedHeadAssetKey() -> String? {
        if let override = propOverride?.headAsset { return override }
        if let equipped = resolvedAssetKey(for: .head) { return equipped }
        if state == .royalPose, PenguinRigAsset.image(PenguinRigAsset.crown) != nil {
            return PenguinRigAsset.crown
        }
        return nil
    }

    private func resolvedBodyAssetKey() -> String? {
        if let override = propOverride?.bodyAsset { return override }
        if let equipped = resolvedAssetKey(for: .body) { return equipped }
        if state == .shopkeeper, PenguinRigAsset.image(PenguinRigAsset.apron) != nil {
            return PenguinRigAsset.apron
        }
        return nil
    }

    private func resolvedHandAssetKey() -> String? {
        if let override = propOverride?.handAsset { return override }
        if state == .writing, PenguinRigAsset.image(PenguinRigAsset.pencilPad) != nil {
            return PenguinRigAsset.pencilPad
        }
        return resolvedAssetKey(for: .hand)
    }

    private func shouldUseSpringScarf() -> Bool {
        if let override = propOverride?.useSpringScarf { return override }
        guard let itemID = outfitSlots[PenguinOutfitSlot.neck.rawValue], !itemID.isEmpty else {
            return false
        }
        return itemID.localizedCaseInsensitiveContains("scarf") || itemID == "outfit_neck_sage"
    }

    private func resolvedAssetKey(for slot: PenguinOutfitSlot) -> String? {
        switch slot {
        case .neck:
            if let override = propOverride?.neckAsset { return override }
        case .aura:
            if let override = propOverride?.auraAsset { return override }
        default:
            break
        }
        guard let itemID = outfitSlots[slot.rawValue], !itemID.isEmpty else { return nil }
        if let item = app?.commerce.items.first(where: { $0.id == itemID }), !item.assetKey.isEmpty {
            return item.assetKey
        }
        switch itemID {
        case "legacy_scarf": return "stk_outfit_neck_scarf"
        case "legacy_bow": return "stk_outfit_head_bow"
        case "legacy_star": return "stk_outfit_aura_star"
        default:
            if itemID.hasPrefix("stk_") || itemID.hasPrefix("rig_") { return itemID }
            return "stk_\(itemID)"
        }
    }
}

// MARK: - Unified Die-Cut Sticker Outline Modifier

private struct UnifiedDieCutStickerModifier: ViewModifier {
    let enabled: Bool
    let borderWidth: CGFloat
    let shadowRadius: CGFloat

    func body(content: Content) -> some View {
        if enabled {
            let d = borderWidth
            content
                .compositingGroup()
                .shadow(color: Palette.stickerWhite, radius: 0.5, x: d, y: 0)
                .shadow(color: Palette.stickerWhite, radius: 0.5, x: -d, y: 0)
                .shadow(color: Palette.stickerWhite, radius: 0.5, x: 0, y: d)
                .shadow(color: Palette.stickerWhite, radius: 0.5, x: 0, y: -d)
                .shadow(color: Palette.shadow.opacity(0.14), radius: shadowRadius, x: 0, y: shadowRadius * 0.6)
        } else {
            content
        }
    }
}

// MARK: - Expressive Hand-Drawn Face Layer (Eyes, Blink, Gaze, Beak, Blush)

private struct PenguinRigFaceLayer: View {
    let pose: RigPose
    let world: [PenguinBoneID: WorldBoneTransform]
    let baseSide: CGFloat

    var body: some View {
        let eyesW = world[.eyes] ?? WorldBoneTransform(x: 0, y: -0.155, rotationDeg: 0, scaleX: 1, scaleY: 1)
        let beakW = world[.beak] ?? WorldBoneTransform(x: 0, y: -0.095, rotationDeg: 0, scaleX: 1, scaleY: 1)
        let blushW = world[.blush] ?? WorldBoneTransform(x: 0, y: -0.108, rotationDeg: 0, scaleX: 1, scaleY: 1)

        ZStack {
            // Rosy coral-pencil cheeks
            blushView(blushW: blushW)

            // Expressive eyes with autonomous blink & pupil gaze tracking
            eyesView(eyesW: eyesW)

            // Animated honey-gold beak
            beakView(beakW: beakW)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func blushView(blushW: WorldBoneTransform) -> some View {
        let cx = CGFloat(blushW.x) * baseSide
        let cy = CGFloat(blushW.y) * baseSide
        let spread = baseSide * 0.168
        let w = baseSide * 0.098 * CGFloat(blushW.scaleX)
        let h = baseSide * 0.056 * CGFloat(blushW.scaleY)
        let alpha = min(0.72, max(0.24, 0.50 * pose.blushIntensity))

        HStack(spacing: spread * 2 - w) {
            Ellipse()
                .fill(Palette.coral.opacity(alpha))
                .frame(width: w, height: h)
                .blur(radius: max(0.8, baseSide * 0.012))
            Ellipse()
                .fill(Palette.coral.opacity(alpha))
                .frame(width: w, height: h)
                .blur(radius: max(0.8, baseSide * 0.012))
        }
        .rotationEffect(.degrees(blushW.rotationDeg))
        .offset(x: cx, y: cy)
    }

    @ViewBuilder
    private func eyesView(eyesW: WorldBoneTransform) -> some View {
        let cx = CGFloat(eyesW.x) * baseSide
        let cy = CGFloat(eyesW.y) * baseSide
        // Wide baby-schema kawaii eye spacing matching concept_01_cottage.jpg & concept_04_editor.jpg!
        let eyeSpread = baseSide * 0.232
        let eyeSize = baseSide * 0.088

        HStack(spacing: eyeSpread - eyeSize) {
            singleEye(isLeft: true, size: eyeSize)
            singleEye(isLeft: false, size: eyeSize)
        }
        .scaleEffect(x: CGFloat(eyesW.scaleX), y: CGFloat(eyesW.scaleY))
        .rotationEffect(.degrees(eyesW.rotationDeg))
        .offset(x: cx, y: cy)
    }

    @ViewBuilder
    private func singleEye(isLeft: Bool, size s: CGFloat) -> some View {
        let pencilInk = Palette.penguinEyeInk.opacity(0.92)
        let catchlight = Palette.stickerWhite
        let stroke = max(1.5, baseSide * 0.021)
        let gazeDX = CGFloat(pose.gazeOffset.x) * s * 0.18
        let gazeDY = CGFloat(pose.gazeOffset.y) * s * 0.14
        let openSquash = max(0.12, 1.0 - pose.blinkAmount * 0.88)

        ZStack {
            switch pose.eyes {
            case .open, .focused:
                let heightRatio: CGFloat = (pose.eyes == .focused) ? 0.68 : 0.76
                let widthRatio: CGFloat = (pose.eyes == .focused) ? 0.68 : 0.72
                ZStack {
                    Ellipse()
                        .fill(pencilInk)
                        .frame(width: s * widthRatio, height: s * heightRatio)
                    Circle()
                        .fill(catchlight)
                        .frame(width: s * 0.24, height: s * 0.24)
                        .offset(x: -s * 0.11 + gazeDX * 0.35, y: -s * 0.13 + gazeDY * 0.35)
                    Circle()
                        .fill(catchlight.opacity(0.72))
                        .frame(width: s * 0.10, height: s * 0.10)
                        .offset(x: s * 0.12 + gazeDX * 0.25, y: s * 0.12 + gazeDY * 0.25)
                }
                .offset(x: gazeDX, y: gazeDY)
                .scaleEffect(x: 1.0, y: openSquash)

            case .pleading:
                ZStack {
                    Ellipse()
                        .fill(pencilInk)
                        .frame(width: s * 0.82, height: s * 0.88)
                    Circle()
                        .fill(catchlight)
                        .frame(width: s * 0.30, height: s * 0.30)
                        .offset(x: -s * 0.12 + gazeDX * 0.35, y: -s * 0.15 + gazeDY * 0.35)
                    Circle()
                        .fill(catchlight.opacity(0.88))
                        .frame(width: s * 0.14, height: s * 0.14)
                        .offset(x: s * 0.13 + gazeDX * 0.35, y: s * 0.14 + gazeDY * 0.35)
                }
                .offset(x: gazeDX, y: gazeDY)
                .scaleEffect(x: 1.0, y: openSquash)

            case .happy:
                HappyEyeArcShape(deep: false)
                    .stroke(pencilInk, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                    .frame(width: s * 0.96, height: s * 0.50)

            case .bliss:
                HappyEyeArcShape(deep: true)
                    .stroke(pencilInk, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                    .frame(width: s * 1.04, height: s * 0.56)

            case .blink:
                BlinkEyeArcShape()
                    .stroke(pencilInk, style: StrokeStyle(lineWidth: stroke * 0.92, lineCap: .round))
                    .frame(width: s * 0.86, height: s * 0.24)

            case .sleepy:
                SleepyEyeArcShape()
                    .stroke(pencilInk, style: StrokeStyle(lineWidth: stroke * 0.92, lineCap: .round))
                    .frame(width: s * 0.88, height: s * 0.32)
                    .rotationEffect(.degrees(isLeft ? 5 : -5))
            }
        }
        .frame(width: s, height: s)
    }

    @ViewBuilder
    private func beakView(beakW: WorldBoneTransform) -> some View {
        let cx = CGFloat(beakW.x) * baseSide
        let cy = CGFloat(beakW.y) * baseSide
        let w = baseSide * 0.104
        let h = baseSide * 0.066
        let pencilInk = Palette.penguinEyeInk.opacity(0.86)
        let stroke = max(1.15, baseSide * 0.0145)

        ZStack {
            switch pose.beak {
            case .closed:
                ClosedBeakShape()
                    .fill(Palette.fish)
                    .overlay(
                        Ellipse()
                            .fill(Palette.stickerWhite.opacity(0.42))
                            .frame(width: w * 0.42, height: h * 0.24)
                            .offset(y: -h * 0.16)
                    )
                    .overlay(ClosedBeakShape().stroke(pencilInk, lineWidth: stroke))
                BeakSmileCreaseShape()
                    .stroke(pencilInk.opacity(0.75), style: StrokeStyle(lineWidth: stroke * 0.68, lineCap: .round))
                    .frame(width: w * 0.76, height: h * 0.28)
                    .offset(y: h * 0.03)

            case .smileOpen:
                OpenSmileMouthShape()
                    .fill(Palette.coral)
                    .overlay(OpenSmileMouthShape().stroke(pencilInk, lineWidth: stroke))
                    .frame(width: w * 0.78, height: h * 0.74)
                    .offset(y: h * 0.20)
                UpperBeakLidShape()
                    .fill(Palette.fish)
                    .overlay(UpperBeakLidShape().stroke(pencilInk, lineWidth: stroke))
                    .frame(width: w * 0.98, height: h * 0.58)
                    .offset(y: -h * 0.12)

            case .chomp:
                OpenSmileMouthShape()
                    .fill(Palette.coral)
                    .overlay(OpenSmileMouthShape().stroke(pencilInk, lineWidth: stroke))
                    .frame(width: w * 0.86, height: h * 0.96)
                    .offset(y: h * 0.24)
                UpperBeakLidShape()
                    .fill(Palette.fish)
                    .overlay(UpperBeakLidShape().stroke(pencilInk, lineWidth: stroke))
                    .frame(width: w * 1.02, height: h * 0.56)
                    .offset(y: -h * 0.20)

            case .oMouth:
                Ellipse()
                    .fill(Palette.coral)
                    .frame(width: w * 0.54, height: h * 0.70)
                    .overlay(
                        Ellipse().stroke(Palette.fish, lineWidth: stroke * 1.35)
                    )
                    .overlay(
                        Ellipse().stroke(pencilInk, lineWidth: stroke * 0.85)
                    )
                    .offset(y: h * 0.06)
            }
        }
        .frame(width: w, height: h)
        .scaleEffect(x: CGFloat(beakW.scaleX), y: CGFloat(beakW.scaleY))
        .rotationEffect(.degrees(beakW.rotationDeg))
        .offset(x: cx, y: cy)
    }
}

// MARK: - Hand-Drawn Facial Shapes

private struct HappyEyeArcShape: Shape {
    let deep: Bool
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let startY = rect.maxY * (deep ? 0.92 : 0.85)
        let ctrlY = rect.minY - (deep ? rect.height * 0.28 : rect.height * 0.06)
        p.move(to: CGPoint(x: rect.minX, y: startY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: startY),
            control: CGPoint(x: rect.midX, y: ctrlY)
        )
        return p
    }
}

private struct BlinkEyeArcShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.midY),
            control: CGPoint(x: rect.midX, y: rect.maxY)
        )
        return p
    }
}

private struct SleepyEyeArcShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.2))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.2),
            control: CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.25)
        )
        return p
    }
}

private struct ClosedBeakShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.midY),
            control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.18)
        )
        p.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.midY),
            control: CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.22)
        )
        p.closeSubpath()
        return p
    }
}

private struct UpperBeakLidShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY * 0.85))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY * 0.85),
            control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.20)
        )
        p.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY * 0.85),
            control: CGPoint(x: rect.midX, y: rect.maxY * 1.15)
        )
        p.closeSubpath()
        return p
    }
}

private struct OpenSmileMouthShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.08, y: rect.minY + rect.height * 0.20))
        p.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.08, y: rect.minY + rect.height * 0.20))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + rect.width * 0.08, y: rect.minY + rect.height * 0.20),
            control: CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.35)
        )
        p.closeSubpath()
        return p
    }
}

private struct BeakSmileCreaseShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.maxY)
        )
        return p
    }
}
