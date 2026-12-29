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
        true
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

/// 60/120fps SwiftUI Soft-Body Mochi Skeletal Renderer for Pip.
/// Renders Pip as one continuous bone-skinned watercolor-and-pencil penguin matching
/// `stk_penguin_idle` with zero neck seam, seamless wing-to-coat fusion, and live outfit sockets.
struct PenguinRigView: View {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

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
        return !animated || reduceMotion || quiet || scenePhase != .active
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
        .transaction { $0.animation = nil }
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
                    .frame(width: baseSide * 0.54 * pose.shadowScale, height: baseSide * 0.12)
                    .blur(radius: max(1.2, baseSide * 0.018))
                    .offset(y: baseSide * 0.425)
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

            // 3. Unified Soft-Body Mochi Penguin + Socket-Parented Outfits
            unifiedMochiPenguin(pose: pose, world: world, baseSide: baseSide)
                .scaleEffect(x: turnScaleX, y: 1)
                .modifier(UnifiedDieCutStickerModifier(
                    enabled: showDieCutOutline,
                    borderWidth: max(1.6, min(3.2, baseSide * 0.022)),
                    shadowRadius: max(2.0, baseSide * 0.024)
                ))
        }
        .frame(width: size, height: size)
        .allowsHitTesting(isInteractive)
        .transaction { $0.animation = nil }
    }

    // MARK: - Unified Soft-Body Mochi Penguin Assembly

    private func frontHugBlend(localRotationDeg: Double, isLeft: Bool) -> Double {
        let inwardDeg = isLeft ? -localRotationDeg : localRotationDeg
        return PenguinMochiSkinning.smoothstep(6.0, 16.0, inwardDeg)
    }

    @ViewBuilder
    private func unifiedMochiPenguin(
        pose: RigPose,
        world: [PenguinBoneID: WorldBoneTransform],
        baseSide: CGFloat
    ) -> some View {
        let leftHugAlpha = frontHugBlend(localRotationDeg: pose.transform(for: .leftFlipper).rotationDeg, isLeft: true)
        let rightHugAlpha = frontHugBlend(localRotationDeg: pose.transform(for: .rightFlipper).rotationDeg, isLeft: false)
        let grainUIImage = PenguinRigAsset.image(PenguinRigAsset.torso)

        let bodyKey = resolvedBodyAssetKey()
        let isApron = (bodyKey == PenguinRigAsset.apron)
        let clippedBodyImage: UIImage? = (!isApron ? bodyKey.flatMap { PenguinRigAsset.image($0) } : nil)

        ZStack {
            // 1. Seamless one-piece bone-skinned mochi body, webbed feet, outward wings, fitted torso garment & face
            PenguinUnifiedMochiBaseCanvas(
                pose: pose,
                world: world,
                baseSide: baseSide,
                leftHugAlpha: leftHugAlpha,
                rightHugAlpha: rightHugAlpha,
                grainImage: grainUIImage,
                bodyOutfitImage: clippedBodyImage,
                bodyOutfitKey: isApron ? nil : bodyKey
            )
            .frame(width: size, height: size)
            .allowsHitTesting(false)

            // 2. Body socket fallback (shopkeeper apron or missing asset)
            if let bodyKey, (isApron || clippedBodyImage == nil), let bodyW = world[.bodySocket] {
                bonePositionedAsset(
                    name: bodyKey,
                    label: "body",
                    tint: Color("sageSoft"),
                    width: baseSide * (isApron ? 0.58 : 0.62),
                    height: baseSide * (isApron ? 0.46 : 0.52),
                    pivot: UnitPoint(x: 0.5, y: isApron ? 0.30 : 0.48),
                    world: bodyW,
                    baseSide: baseSide
                )
            }

            // 3. Neck socket & seamless 2-bone spring-physics knitted scarf
            neckAndScarfLayer(world: world, baseSide: baseSide)

            // 4. Writing sketchbook cradled against left tummy
            let handKey = resolvedHandAssetKey()
            let isPencilPad = (handKey == PenguinRigAsset.pencilPad)
            if isPencilPad, let padImg = PenguinRigAsset.image(PenguinRigAsset.pencilPad), let torsoW = world[.torso] {
                let padWorld = WorldBoneTransform(
                    x: torsoW.x - 0.052,
                    y: torsoW.y + 0.135,
                    rotationDeg: torsoW.rotationDeg - 6.0,
                    scaleX: torsoW.scaleX,
                    scaleY: torsoW.scaleY
                )
                boneSprite(
                    image: padImg,
                    width: baseSide * 0.29,
                    height: baseSide * 0.29,
                    pivot: .center,
                    world: padWorld,
                    baseSide: baseSide
                )
            }

            // 5. Front tummy-hugging flippers (clipped strictly inside Pip's outer silhouette so shoulders stay 100% smooth)
            if leftHugAlpha > 0.01 || rightHugAlpha > 0.01 {
                PenguinFrontHugFlippersCanvas(
                    world: world,
                    baseSide: baseSide,
                    leftHugAlpha: leftHugAlpha,
                    rightHugAlpha: rightHugAlpha,
                    grainImage: grainUIImage
                )
                .frame(width: size, height: size)
                .allowsHitTesting(false)
            }

            // 6. Scribbling cedar pencil or handheld socket prop (starlight lantern, etc.)
            if isPencilPad, let pencilImg = PenguinRigAsset.image(PenguinRigAsset.pencil), let handW = world[.handSocket] {
                let pencilWorld = WorldBoneTransform(
                    x: handW.x - 0.018,
                    y: handW.y + 0.105,
                    rotationDeg: handW.rotationDeg - 28.0,
                    scaleX: handW.scaleX,
                    scaleY: handW.scaleY
                )
                boneSprite(
                    image: pencilImg,
                    width: baseSide * 0.21,
                    height: baseSide * 0.21,
                    pivot: UnitPoint(x: 0.48, y: 0.52),
                    world: pencilWorld,
                    baseSide: baseSide
                )
            } else if let key = handKey, let handW = world[.handSocket] {
                let isUprightProp = (key == "stk_outfit_hand_teacup" || key == "stk_outfit_hand_lantern")
                let stabilizedHand = isUprightProp
                    ? WorldBoneTransform(
                        x: handW.x,
                        y: handW.y,
                        rotationDeg: max(-8.0, min(8.0, handW.rotationDeg * 0.10)),
                        scaleX: handW.scaleX,
                        scaleY: handW.scaleY
                    )
                    : handW
                bonePositionedAsset(
                    name: key,
                    label: "hand",
                    tint: Color("butterSoft"),
                    width: baseSide * 0.30,
                    height: baseSide * 0.30,
                    pivot: .center,
                    world: stabilizedHand,
                    baseSide: baseSide
                )
            }

            // 7. Head socket (royal crown, lavender bow, winter knit beanie)
            if let headKey = resolvedHeadAssetKey(), let headSockW = world[.headSocket] {
                let isCrown = (headKey == PenguinRigAsset.crown)
                bonePositionedAsset(
                    name: headKey,
                    label: "head",
                    tint: Color("lavenderSoft"),
                    width: baseSide * (isCrown ? 0.29 : 0.42),
                    height: baseSide * (isCrown ? 0.24 : 0.36),
                    pivot: UnitPoint(x: 0.5, y: isCrown ? 0.84 : 0.72),
                    world: headSockW,
                    baseSide: baseSide
                )
            }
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
            if let tailImg = PenguinRigAsset.image(PenguinRigAsset.scarfTail),
               let tail1W = world[.scarfTail1],
               let tail2W = world[.scarfTail2] {
                let tailW = baseSide * 0.30
                let tailH = baseSide * 0.30

                Group {
                    boneSprite(
                        image: tailImg,
                        width: tailW,
                        height: tailH,
                        pivot: UnitPoint(x: 0.5, y: 0.12),
                        world: tail1W,
                        baseSide: baseSide,
                        clipTopFraction: 0.0,
                        clipBottomFraction: 0.58
                    )

                    boneSprite(
                        image: tailImg,
                        width: tailW,
                        height: tailH,
                        pivot: UnitPoint(x: 0.5, y: 0.413),
                        world: tail2W,
                        baseSide: baseSide,
                        clipTopFraction: 0.40,
                        clipBottomFraction: 1.0
                    )
                }
                .hueRotation(.degrees(isCoralScarf ? -95 : 0))
            }

            boneSprite(
                image: scarfNeckImg,
                width: baseSide * 0.55,
                height: baseSide * 0.24,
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
                y: neckW.y + 0.052,
                rotationDeg: neckW.rotationDeg,
                scaleX: neckW.scaleX,
                scaleY: neckW.scaleY
            )
            bonePositionedAsset(
                name: neckKey,
                label: "neck",
                tint: Color("accentCoralSoft"),
                width: baseSide * 0.42,
                height: baseSide * 0.28,
                pivot: .center,
                world: collarW,
                baseSide: baseSide
            )
        }
    }

    // MARK: - Bone Placement Primitives (For Socket Outfits & Scarf)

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
        clipBottomFraction: CGFloat? = nil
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
                if let top = clipTopFraction, let bottom = clipBottomFraction {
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
            let diag = borderWidth * 0.72
            content
                .compositingGroup()
                .shadow(color: Palette.stickerWhite, radius: 0.4, x: d, y: 0)
                .shadow(color: Palette.stickerWhite, radius: 0.4, x: -d, y: 0)
                .shadow(color: Palette.stickerWhite, radius: 0.4, x: 0, y: d)
                .shadow(color: Palette.stickerWhite, radius: 0.4, x: 0, y: -d)
                .shadow(color: Palette.stickerWhite, radius: 0.4, x: diag, y: diag)
                .shadow(color: Palette.stickerWhite, radius: 0.4, x: -diag, y: -diag)
                .shadow(color: Palette.shadow.opacity(0.14), radius: shadowRadius, x: 0, y: shadowRadius * 0.6)
        } else {
            content
        }
    }
}

// MARK: - Fixed Storybook Illustration Palette & Bone-Weighted Bézier Skinning

private enum PenguinMochiPalette {
    static let outlineInk = Color(.sRGB, red: 94.0 / 255.0, green: 79.0 / 255.0, blue: 75.0 / 255.0, opacity: 1.0)
    static let beakInk = Color(.sRGB, red: 106.0 / 255.0, green: 88.0 / 255.0, blue: 80.0 / 255.0, opacity: 0.96)
    static let innerDividerInk = Color(.sRGB, red: 122.0 / 255.0, green: 107.0 / 255.0, blue: 102.0 / 255.0, opacity: 0.78)
    static let eyeEspresso = Color(.sRGB, red: 72.0 / 255.0, green: 56.0 / 255.0, blue: 51.0 / 255.0, opacity: 1.0)
    static let catchlightCream = Color(.sRGB, red: 1.0, green: 0.99, blue: 0.965, opacity: 0.96)

    static let coatTop = Color(.sRGB, red: 190.0 / 255.0, green: 184.0 / 255.0, blue: 209.0 / 255.0, opacity: 1.0)
    static let coatMid = Color(.sRGB, red: 179.0 / 255.0, green: 173.0 / 255.0, blue: 198.0 / 255.0, opacity: 1.0)
    static let coatHip = Color(.sRGB, red: 160.0 / 255.0, green: 153.0 / 255.0, blue: 182.0 / 255.0, opacity: 1.0)
    static let crownHighlight = Color(.sRGB, red: 224.0 / 255.0, green: 219.0 / 255.0, blue: 240.0 / 255.0, opacity: 0.84)

    static let bellyCream = Color(.sRGB, red: 251.0 / 255.0, green: 248.0 / 255.0, blue: 240.0 / 255.0, opacity: 1.0)
    static let bellyWarmShade = Color(.sRGB, red: 236.0 / 255.0, green: 223.0 / 255.0, blue: 205.0 / 255.0, opacity: 0.92)

    static let footGoldTop = Color(.sRGB, red: 247.0 / 255.0, green: 205.0 / 255.0, blue: 147.0 / 255.0, opacity: 1.0)
    static let footGoldBottom = Color(.sRGB, red: 238.0 / 255.0, green: 187.0 / 255.0, blue: 122.0 / 255.0, opacity: 1.0)

    static let beakGold = Color(.sRGB, red: 246.0 / 255.0, green: 202.0 / 255.0, blue: 143.0 / 255.0, opacity: 1.0)
    static let beakHighlight = Color(.sRGB, red: 254.0 / 255.0, green: 235.0 / 255.0, blue: 204.0 / 255.0, opacity: 0.65)
    static let mouthCoral = Color(.sRGB, red: 210.0 / 255.0, green: 128.0 / 255.0, blue: 118.0 / 255.0, opacity: 1.0)
    static let tonguePink = Color(.sRGB, red: 246.0 / 255.0, green: 176.0 / 255.0, blue: 168.0 / 255.0, opacity: 1.0)
    static let blushRose = Color(.sRGB, red: 244.0 / 255.0, green: 160.0 / 255.0, blue: 156.0 / 255.0, opacity: 1.0)
}

private enum PenguinMochiSkinning {
    typealias Vec2 = (Double, Double)
    typealias CubicSeg = (Vec2, Vec2, Vec2, Vec2)

    static let torsoRestY: Double = 0.04
    static let headRestY: Double = -0.14

    /// Continuous 1-piece baby-schema mochi silhouette matching `stk_penguin_idle.png`.
    static let outerCubics: [CubicSeg] = [
        ((0.000, -0.382), (0.146, -0.382), (0.234, -0.298), (0.238, -0.172)),
        ((0.238, -0.172), (0.242, -0.065), (0.268, 0.045), (0.264, 0.168)),
        ((0.264, 0.168), (0.258, 0.286), (0.162, 0.336), (0.000, 0.336)),
        ((0.000, 0.336), (-0.162, 0.336), (-0.258, 0.286), (-0.264, 0.168)),
        ((-0.264, 0.168), (-0.268, 0.045), (-0.242, -0.065), (-0.238, -0.172)),
        ((-0.238, -0.172), (-0.234, -0.298), (-0.146, -0.382), (0.000, -0.382))
    ]

    /// Airy tall white eye arches + soft widow's-peak kissing beak + unbroken plump cream belly.
    static let innerCreamCubics: [CubicSeg] = [
        ((0.000, -0.172), (0.018, -0.172), (0.026, -0.280), (0.114, -0.280)),
        ((0.114, -0.280), (0.188, -0.280), (0.206, -0.192), (0.184, -0.104)),
        ((0.184, -0.104), (0.152, -0.046), (0.164, 0.006), (0.192, 0.088)),
        ((0.192, 0.088), (0.214, 0.158), (0.204, 0.262), (0.128, 0.314)),
        ((0.128, 0.314), (0.072, 0.333), (-0.072, 0.333), (-0.128, 0.314)),
        ((-0.128, 0.314), (-0.204, 0.262), (-0.214, 0.158), (-0.192, 0.088)),
        ((-0.192, 0.088), (-0.164, 0.006), (-0.152, -0.046), (-0.184, -0.104)),
        ((-0.184, -0.104), (-0.206, -0.192), (-0.188, -0.280), (-0.114, -0.280)),
        ((-0.114, -0.280), (-0.026, -0.280), (-0.018, -0.172), (0.000, -0.172))
    ]

    /// Canonical downward (`0°`) stubby rounded baby wing (`c0` outer edge, `c1` tip, `c2` inner edge, `c3` shoulder cap).
    static let wingCubics: [CubicSeg] = [
        ((-0.36, -0.10), (-0.48, 0.18), (-0.46, 0.66), (-0.14, 0.88)),
        ((-0.14, 0.88), (0.06, 0.98), (0.28, 0.88), (0.36, 0.64)),
        ((0.36, 0.64), (0.42, 0.40), (0.36, 0.08), (0.22, -0.12)),
        ((0.22, -0.12), (0.08, -0.26), (-0.18, -0.26), (-0.36, -0.10))
    ]

    /// Cute 3-toed webbed duck foot in local foot coordinates.
    static let footCubics: [CubicSeg] = [
        ((-0.26, -0.22), (-0.46, 0.02), (-0.50, 0.34), (-0.34, 0.44)),
        ((-0.34, 0.44), (-0.24, 0.50), (-0.15, 0.40), (-0.12, 0.32)),
        ((-0.12, 0.32), (-0.08, 0.48), (0.08, 0.50), (0.13, 0.33)),
        ((0.13, 0.33), (0.18, 0.44), (0.30, 0.46), (0.38, 0.36)),
        ((0.38, 0.36), (0.48, 0.22), (0.40, -0.05), (0.22, -0.22)),
        ((0.22, -0.22), (0.06, -0.30), (-0.10, -0.30), (-0.26, -0.22))
    ]

    static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        guard edge1 != edge0 else { return x >= edge1 ? 1.0 : 0.0 }
        let t = min(1.0, max(0.0, (x - edge0) / (edge1 - edge0)))
        return t * t * (3.0 - 2.0 * t)
    }

    static func headWeight(forRestY ry: Double) -> Double {
        1.0 - smoothstep(-0.10, 0.09, ry)
    }

    static func transformNorm(
        rx: Double,
        ry: Double,
        anchorX: Double,
        anchorY: Double,
        world: WorldBoneTransform
    ) -> Vec2 {
        let dx = (rx - anchorX) * world.scaleX
        let dy = (ry - anchorY) * world.scaleY
        let rad = world.rotationDeg * .pi / 180.0
        let c = cos(rad)
        let s = sin(rad)
        return (world.x + dx * c - dy * s, world.y + dx * s + dy * c)
    }

    static func skinPoint(
        _ pt: Vec2,
        torsoW: WorldBoneTransform,
        headW: WorldBoneTransform,
        center: CGPoint,
        baseSide: CGFloat
    ) -> CGPoint {
        let w = headWeight(forRestY: pt.1)
        let t = transformNorm(rx: pt.0, ry: pt.1, anchorX: 0.0, anchorY: torsoRestY, world: torsoW)
        let h = transformNorm(rx: pt.0, ry: pt.1, anchorX: 0.0, anchorY: headRestY, world: headW)
        let nx = (1.0 - w) * t.0 + w * h.0
        let ny = (1.0 - w) * t.1 + w * h.1
        return CGPoint(x: center.x + CGFloat(nx) * baseSide, y: center.y + CGFloat(ny) * baseSide)
    }

    private static func midpoint(_ a: Vec2, _ b: Vec2) -> Vec2 {
        ((a.0 + b.0) * 0.5, (a.1 + b.1) * 0.5)
    }

    private static func appendSubdividedCubic(
        to path: inout Path,
        seg: CubicSeg,
        depth: Int,
        torsoW: WorldBoneTransform,
        headW: WorldBoneTransform,
        center: CGPoint,
        baseSide: CGFloat
    ) {
        if depth <= 0 {
            let c1 = skinPoint(seg.1, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
            let c2 = skinPoint(seg.2, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
            let p3 = skinPoint(seg.3, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
            path.addCurve(to: p3, control1: c1, control2: c2)
            return
        }
        let m01 = midpoint(seg.0, seg.1)
        let m12 = midpoint(seg.1, seg.2)
        let m23 = midpoint(seg.2, seg.3)
        let m012 = midpoint(m01, m12)
        let m123 = midpoint(m12, m23)
        let mid = midpoint(m012, m123)
        appendSubdividedCubic(to: &path, seg: (seg.0, m01, m012, mid), depth: depth - 1, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
        appendSubdividedCubic(to: &path, seg: (mid, m123, m23, seg.3), depth: depth - 1, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
    }

    static func buildSkinnedClosedPath(
        cubics: [CubicSeg],
        torsoW: WorldBoneTransform,
        headW: WorldBoneTransform,
        center: CGPoint,
        baseSide: CGFloat
    ) -> Path {
        var path = Path()
        guard let first = cubics.first else { return path }
        path.move(to: skinPoint(first.0, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide))
        for seg in cubics {
            appendSubdividedCubic(to: &path, seg: seg, depth: 2, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
        }
        path.closeSubpath()
        return path
    }

    static func buildBottomBellyArc(
        torsoW: WorldBoneTransform,
        headW: WorldBoneTransform,
        center: CGPoint,
        baseSide: CGFloat
    ) -> Path {
        var path = Path()
        let segRight = outerCubics[2]
        let segLeft = outerCubics[3]
        path.move(to: skinPoint(segRight.0, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide))
        appendSubdividedCubic(to: &path, seg: segRight, depth: 1, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
        appendSubdividedCubic(to: &path, seg: segLeft, depth: 1, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
        return path
    }

    static func buildCrownHighlightArc(
        torsoW: WorldBoneTransform,
        headW: WorldBoneTransform,
        center: CGPoint,
        baseSide: CGFloat
    ) -> Path {
        var path = Path()
        let seg: CubicSeg = ((-0.172, -0.242), (-0.150, -0.312), (-0.096, -0.350), (-0.040, -0.358))
        path.move(to: skinPoint(seg.0, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide))
        appendSubdividedCubic(to: &path, seg: seg, depth: 1, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
        return path
    }

    struct WingGeometry {
        let closedPath: Path
        let visibleOutlinePath: Path
        let upperCheerStub: Path
        let lowerArmpitStub: Path
    }

    static func buildWingGeometry(
        isLeft: Bool,
        flipperW: WorldBoneTransform,
        torsoW: WorldBoneTransform,
        headW: WorldBoneTransform,
        center: CGPoint,
        baseSide: CGFloat,
        lengthMultiplier: CGFloat = 1.0
    ) -> WingGeometry {
        let sgn: Double = isLeft ? -1.0 : 1.0
        // Anchor shoulder smoothly on the skinned upper-side coat so tilt/nod never detaches wings
        let shoulder = skinPoint((sgn * 0.204, -0.036), torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
        let flW = baseSide * 0.192 * CGFloat(flipperW.scaleX)
        let flH = baseSide * 0.228 * lengthMultiplier * CGFloat(flipperW.scaleY)
        let rad = flipperW.rotationDeg * .pi / 180.0
        let c = CGFloat(cos(rad))
        let s = CGFloat(sin(rad))

        func mapWing(_ p: Vec2) -> CGPoint {
            let lx = CGFloat(isLeft ? p.0 : -p.0) * flW
            let ly = CGFloat(p.1) * flH
            return CGPoint(x: shoulder.x + lx * c - ly * s, y: shoulder.y + lx * s + ly * c)
        }

        var closed = Path()
        closed.move(to: mapWing(wingCubics[0].0))
        for seg in wingCubics {
            closed.addCurve(to: mapWing(seg.3), control1: mapWing(seg.1), control2: mapWing(seg.2))
        }
        closed.closeSubpath()

        // Visible forearm + rounded paddle tip (skipping shoulder root cap so root fuses seamlessly into coat)
        func evalWingSeg(_ seg: CubicSeg, _ t: Double) -> CGPoint {
            let mt = 1.0 - t
            let x = mt * mt * mt * seg.0.0 + 3 * mt * mt * t * seg.1.0 + 3 * mt * t * t * seg.2.0 + t * t * t * seg.3.0
            let y = mt * mt * mt * seg.0.1 + 3 * mt * mt * t * seg.1.1 + 3 * mt * t * t * seg.2.1 + t * t * t * seg.3.1
            return mapWing((x, y))
        }

        var vis = Path()
        let startT = 0.26
        vis.move(to: evalWingSeg(wingCubics[0], startT))
        for i in 1...10 {
            let t = startT + (1.0 - startT) * (Double(i) / 10.0)
            vis.addLine(to: evalWingSeg(wingCubics[0], t))
        }
        vis.addCurve(to: mapWing(wingCubics[1].3), control1: mapWing(wingCubics[1].1), control2: mapWing(wingCubics[1].2))
        for i in 1...10 {
            let t = 0.74 * (Double(i) / 10.0)
            vis.addLine(to: evalWingSeg(wingCubics[2], t))
        }

        var upperStub = Path()
        upperStub.move(to: evalWingSeg(wingCubics[0], 0.0))
        for i in 1...6 {
            upperStub.addLine(to: evalWingSeg(wingCubics[0], 0.34 * Double(i) / 6.0))
        }

        var lowerStub = Path()
        lowerStub.move(to: evalWingSeg(wingCubics[2], 0.66))
        for i in 1...6 {
            lowerStub.addLine(to: evalWingSeg(wingCubics[2], 0.66 + 0.34 * Double(i) / 6.0))
        }

        return WingGeometry(
            closedPath: closed,
            visibleOutlinePath: vis,
            upperCheerStub: upperStub,
            lowerArmpitStub: lowerStub
        )
    }

    static func buildFootPath(
        isLeft: Bool,
        footW: WorldBoneTransform,
        center: CGPoint,
        baseSide: CGFloat
    ) -> Path {
        let fx = center.x + CGFloat(footW.x) * baseSide
        let fy = center.y + CGFloat(footW.y) * baseSide
        let fw = baseSide * 0.168 * CGFloat(footW.scaleX)
        let fh = baseSide * 0.144 * CGFloat(footW.scaleY)
        let rad = footW.rotationDeg * .pi / 180.0
        let c = CGFloat(cos(rad))
        let s = CGFloat(sin(rad))

        func mapFoot(_ p: Vec2) -> CGPoint {
            let lx = CGFloat(isLeft ? p.0 : -p.0) * fw
            let ly = CGFloat(p.1) * fh
            return CGPoint(x: fx + lx * c - ly * s, y: fy + lx * s + ly * c)
        }

        var path = Path()
        path.move(to: mapFoot(footCubics[0].0))
        for seg in footCubics {
            path.addCurve(to: mapFoot(seg.3), control1: mapFoot(seg.1), control2: mapFoot(seg.2))
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - Unified Base Canvas (Feet + Seamless Coat & Outward Wings + Cream Belly + Face)

private struct PenguinUnifiedMochiBaseCanvas: View {
    let pose: RigPose
    let world: [PenguinBoneID: WorldBoneTransform]
    let baseSide: CGFloat
    let leftHugAlpha: Double
    let rightHugAlpha: Double
    let grainImage: UIImage?
    var bodyOutfitImage: UIImage? = nil
    var bodyOutfitKey: String? = nil

    var body: some View {
        Canvas { context, canvasSize in
            let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
            let torsoW = world[.torso] ?? WorldBoneTransform(x: 0, y: 0.04, rotationDeg: 0, scaleX: 1, scaleY: 1)
            let headW = world[.head] ?? WorldBoneTransform(x: 0, y: -0.14, rotationDeg: 0, scaleX: 1, scaleY: 1)

            let outerStroke = max(1.4, baseSide * 0.0155)
            let innerStroke = max(1.0, baseSide * 0.0090)
            let roundStroke = StrokeStyle(lineWidth: outerStroke * 2.0, lineCap: .round, lineJoin: .round)

            let resolvedGrain = grainImage.map { context.resolve(Image(uiImage: $0)) }
            let texRect = CGRect(
                x: center.x - baseSide * 0.56,
                y: center.y - baseSide * 0.56,
                width: baseSide * 1.12,
                height: baseSide * 1.12
            )

            // 1. Cute 3-toed webbed honey-gold duck feet
            for isLeft in [true, false] {
                let bone: PenguinBoneID = isLeft ? .leftFoot : .rightFoot
                if let fw = world[bone] {
                    let footPath = PenguinMochiSkinning.buildFootPath(
                        isLeft: isLeft,
                        footW: fw,
                        center: center,
                        baseSide: baseSide
                    )
                    context.stroke(footPath, with: .color(PenguinMochiPalette.outlineInk), style: roundStroke)
                    let fy = center.y + CGFloat(fw.y) * baseSide
                    context.fill(
                        footPath,
                        with: .linearGradient(
                            Gradient(colors: [PenguinMochiPalette.footGoldTop, PenguinMochiPalette.footGoldBottom]),
                            startPoint: CGPoint(x: center.x, y: fy - baseSide * 0.05),
                            endPoint: CGPoint(x: center.x, y: fy + baseSide * 0.07)
                        )
                    )
                }
            }

            // 2. Build skinned 1-piece mochi body & outward wing paths
            let bodyOuterPath = PenguinMochiSkinning.buildSkinnedClosedPath(
                cubics: PenguinMochiSkinning.outerCubics,
                torsoW: torsoW,
                headW: headW,
                center: center,
                baseSide: baseSide
            )
            let innerCreamPath = PenguinMochiSkinning.buildSkinnedClosedPath(
                cubics: PenguinMochiSkinning.innerCreamCubics,
                torsoW: torsoW,
                headW: headW,
                center: center,
                baseSide: baseSide
            )

            let leftOutAlpha = 1.0 - leftHugAlpha
            let rightOutAlpha = 1.0 - rightHugAlpha
            let leftWing = world[.leftFlipper].map {
                PenguinMochiSkinning.buildWingGeometry(
                    isLeft: true, flipperW: $0, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide
                )
            }
            let rightWing = world[.rightFlipper].map {
                PenguinMochiSkinning.buildWingGeometry(
                    isLeft: false, flipperW: $0, torsoW: torsoW, headW: headW, center: center, baseSide: baseSide
                )
            }

            // Stroke-Behind-Fill: draw outer cocoa-pencil outline behind (Body ∪ Outward Wings) so silhouette never breaks!
            if leftOutAlpha > 0.01, let lw = leftWing {
                var wCtx = context
                wCtx.opacity = leftOutAlpha
                wCtx.stroke(lw.closedPath, with: .color(PenguinMochiPalette.outlineInk), style: roundStroke)
            }
            if rightOutAlpha > 0.01, let rw = rightWing {
                var wCtx = context
                wCtx.opacity = rightOutAlpha
                wCtx.stroke(rw.closedPath, with: .color(PenguinMochiPalette.outlineInk), style: roundStroke)
            }
            context.stroke(bodyOuterPath, with: .color(PenguinMochiPalette.outlineInk), style: roundStroke)

            // Fill soft pastel periwinkle-lavender watercolor coat over (Outward Wings ∪ Body)
            let crownPt = PenguinMochiSkinning.skinPoint((0, -0.38), torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
            let bottomPt = PenguinMochiSkinning.skinPoint((0, 0.34), torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
            let coatShading = GraphicsContext.Shading.linearGradient(
                Gradient(stops: [
                    .init(color: PenguinMochiPalette.coatTop, location: 0.0),
                    .init(color: PenguinMochiPalette.coatMid, location: 0.58),
                    .init(color: PenguinMochiPalette.coatHip, location: 1.0)
                ]),
                startPoint: crownPt,
                endPoint: bottomPt
            )

            if leftOutAlpha > 0.01, let lw = leftWing {
                var wCtx = context
                wCtx.opacity = leftOutAlpha
                wCtx.fill(lw.closedPath, with: coatShading)
                if let resolvedGrain {
                    wCtx.clip(to: lw.closedPath)
                    wCtx.blendMode = .multiply
                    wCtx.opacity = leftOutAlpha * 0.48
                    wCtx.draw(resolvedGrain, in: texRect)
                }
            }
            if rightOutAlpha > 0.01, let rw = rightWing {
                var wCtx = context
                wCtx.opacity = rightOutAlpha
                wCtx.fill(rw.closedPath, with: coatShading)
                if let resolvedGrain {
                    wCtx.clip(to: rw.closedPath)
                    wCtx.blendMode = .multiply
                    wCtx.opacity = rightOutAlpha * 0.48
                    wCtx.draw(resolvedGrain, in: texRect)
                }
            }
            context.fill(bodyOuterPath, with: coatShading)
            if let resolvedGrain {
                var texCtx = context
                texCtx.clip(to: bodyOuterPath)
                texCtx.blendMode = .multiply
                texCtx.opacity = 0.48
                texCtx.draw(resolvedGrain, in: texRect)
            }

            // Smooth angle-blended wing-root tuck crease (matches stk_penguin_idle raised V-crease & stk_penguin_waving lower tuck)
            let creaseStyle = StrokeStyle(lineWidth: outerStroke * 0.94, lineCap: .round, lineJoin: .round)
            if leftOutAlpha > 0.01, let lw = leftWing, let lfw = world[.leftFlipper] {
                let localOut = lfw.rotationDeg - torsoW.rotationDeg
                let upperAlpha = leftOutAlpha * PenguinMochiSkinning.smoothstep(78.0, 108.0, localOut)
                let lowerAlpha = leftOutAlpha * (1.0 - PenguinMochiSkinning.smoothstep(52.0, 82.0, localOut))
                if upperAlpha > 0.02 {
                    var cCtx = context
                    cCtx.opacity = upperAlpha
                    cCtx.stroke(lw.upperCheerStub, with: .color(PenguinMochiPalette.outlineInk), style: creaseStyle)
                }
                if lowerAlpha > 0.02 {
                    var cCtx = context
                    cCtx.opacity = lowerAlpha
                    cCtx.stroke(lw.lowerArmpitStub, with: .color(PenguinMochiPalette.outlineInk), style: creaseStyle)
                }
            }
            if rightOutAlpha > 0.01, let rw = rightWing, let rfw = world[.rightFlipper] {
                let localOut = -(rfw.rotationDeg - torsoW.rotationDeg)
                let upperAlpha = rightOutAlpha * PenguinMochiSkinning.smoothstep(78.0, 108.0, localOut)
                let lowerAlpha = rightOutAlpha * (1.0 - PenguinMochiSkinning.smoothstep(52.0, 82.0, localOut))
                if upperAlpha > 0.02 {
                    var cCtx = context
                    cCtx.opacity = upperAlpha
                    cCtx.stroke(rw.upperCheerStub, with: .color(PenguinMochiPalette.outlineInk), style: creaseStyle)
                }
                if lowerAlpha > 0.02 {
                    var cCtx = context
                    cCtx.opacity = lowerAlpha
                    cCtx.stroke(rw.lowerArmpitStub, with: .color(PenguinMochiPalette.outlineInk), style: creaseStyle)
                }
            }

            // Signature glossy pale-lilac highlight bean on upper-left forehead
            let hiArc = PenguinMochiSkinning.buildCrownHighlightArc(
                torsoW: torsoW, headW: headW, center: center, baseSide: baseSide
            )
            context.stroke(
                hiArc,
                with: .color(PenguinMochiPalette.crownHighlight),
                style: StrokeStyle(lineWidth: max(2.0, baseSide * 0.023), lineCap: .round)
            )

            // 3. Unbroken creamy-white face-to-belly patch + warm lower-tummy biscuit shading
            context.fill(innerCreamPath, with: .color(PenguinMochiPalette.bellyCream))
            do {
                var bellyCtx = context
                bellyCtx.clip(to: innerCreamPath)
                let shadeCenter = PenguinMochiSkinning.skinPoint((0, 0.315), torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
                let shadeRect = CGRect(
                    x: shadeCenter.x - baseSide * 0.20,
                    y: shadeCenter.y - baseSide * 0.055,
                    width: baseSide * 0.40,
                    height: baseSide * 0.12
                )
                bellyCtx.addFilter(.blur(radius: max(1.5, baseSide * 0.016)))
                bellyCtx.fill(Path(ellipseIn: shadeRect), with: .color(PenguinMochiPalette.bellyWarmShade))
            }
            if let resolvedGrain {
                var creamTexCtx = context
                creamTexCtx.clip(to: innerCreamPath)
                creamTexCtx.blendMode = .multiply
                creamTexCtx.opacity = 0.18
                creamTexCtx.draw(resolvedGrain, in: texRect)
            }
            context.stroke(
                innerCreamPath,
                with: .color(PenguinMochiPalette.innerDividerInk),
                style: StrokeStyle(lineWidth: innerStroke, lineCap: .round, lineJoin: .round)
            )

            // 3b. Fitted torso garment clipped strictly inside Pip's live outer body contour so sleeves/edges meet Pip's wings with zero side gap
            if let outfitImg = bodyOutfitImage, let bodyW = world[.bodySocket] {
                let isOveralls = (bodyOutfitKey == "stk_outfit_body_overalls")
                let wRatio: CGFloat = isOveralls ? 0.66 : 0.61
                let hRatio: CGFloat = isOveralls ? 0.54 : 0.61
                let pivotY: CGFloat = isOveralls ? 0.48 : 0.50
                let w = baseSide * wRatio
                let h = baseSide * hRatio
                let bx = center.x + CGFloat(bodyW.x) * baseSide
                let by = center.y + CGFloat(bodyW.y) * baseSide

                var outfitCtx = context
                outfitCtx.clip(to: bodyOuterPath)
                outfitCtx.translateBy(x: bx, y: by)
                outfitCtx.rotate(by: .degrees(bodyW.rotationDeg))
                outfitCtx.scaleBy(x: CGFloat(bodyW.scaleX), y: CGFloat(bodyW.scaleY))
                let resolvedOutfit = outfitCtx.resolve(Image(uiImage: outfitImg))
                outfitCtx.draw(
                    resolvedOutfit,
                    in: CGRect(x: -w * 0.5, y: -h * pivotY, width: w, height: h)
                )

                // Redraw wing-root tuck creases on top of the garment so flippers visibly emerge from the garment sides
                if leftOutAlpha > 0.01, let lw = leftWing, let lfw = world[.leftFlipper] {
                    let localOut = lfw.rotationDeg - torsoW.rotationDeg
                    let upperAlpha = leftOutAlpha * PenguinMochiSkinning.smoothstep(78.0, 108.0, localOut)
                    let lowerAlpha = leftOutAlpha * (1.0 - PenguinMochiSkinning.smoothstep(52.0, 82.0, localOut))
                    if upperAlpha > 0.02 {
                        var cCtx = context
                        cCtx.opacity = upperAlpha
                        cCtx.stroke(lw.upperCheerStub, with: .color(PenguinMochiPalette.outlineInk), style: creaseStyle)
                    }
                    if lowerAlpha > 0.02 {
                        var cCtx = context
                        cCtx.opacity = lowerAlpha
                        cCtx.stroke(lw.lowerArmpitStub, with: .color(PenguinMochiPalette.outlineInk), style: creaseStyle)
                    }
                }
                if rightOutAlpha > 0.01, let rw = rightWing, let rfw = world[.rightFlipper] {
                    let localOut = -(rfw.rotationDeg - torsoW.rotationDeg)
                    let upperAlpha = rightOutAlpha * PenguinMochiSkinning.smoothstep(78.0, 108.0, localOut)
                    let lowerAlpha = rightOutAlpha * (1.0 - PenguinMochiSkinning.smoothstep(52.0, 82.0, localOut))
                    if upperAlpha > 0.02 {
                        var cCtx = context
                        cCtx.opacity = upperAlpha
                        cCtx.stroke(rw.upperCheerStub, with: .color(PenguinMochiPalette.outlineInk), style: creaseStyle)
                    }
                    if lowerAlpha > 0.02 {
                        var cCtx = context
                        cCtx.opacity = lowerAlpha
                        cCtx.stroke(rw.lowerArmpitStub, with: .color(PenguinMochiPalette.outlineInk), style: creaseStyle)
                    }
                }
            }

            // Crisp single outer bottom arc over lower belly edge
            let bottomArc = PenguinMochiSkinning.buildBottomBellyArc(
                torsoW: torsoW, headW: headW, center: center, baseSide: baseSide
            )
            context.stroke(
                bottomArc,
                with: .color(PenguinMochiPalette.outlineInk),
                style: StrokeStyle(lineWidth: outerStroke, lineCap: .round, lineJoin: .round)
            )

            // 4. Expressive Kawaii Face Layer (Blush, Eyes, Beak)
            drawFace(in: &context, center: center)
        }
    }

    private func drawFace(in context: inout GraphicsContext, center: CGPoint) {
        let headW = world[.head] ?? WorldBoneTransform(x: 0, y: -0.14, rotationDeg: 0, scaleX: 1, scaleY: 1)
        let eyesW = world[.eyes] ?? WorldBoneTransform(x: 0, y: -0.196, rotationDeg: 0, scaleX: 1, scaleY: 1)
        let beakW = world[.beak] ?? WorldBoneTransform(x: 0, y: -0.164, rotationDeg: 0, scaleX: 1, scaleY: 1)
        let blushW = world[.blush] ?? WorldBoneTransform(x: 0, y: -0.150, rotationDeg: 0, scaleX: 1, scaleY: 1)

        // 4a. Soft rosy-peach cheeks tucked below outer eye corners
        do {
            var blushCtx = context
            let blushAlpha = min(0.80, max(0.28, 0.62 * pose.blushIntensity))
            blushCtx.opacity = blushAlpha
            blushCtx.addFilter(.blur(radius: max(0.7, baseSide * 0.006)))
            let bRad = blushW.rotationDeg * .pi / 180.0
            let bc = CGFloat(cos(bRad))
            let bs = CGFloat(sin(bRad))
            let bw = baseSide * 0.080 * CGFloat(blushW.scaleX)
            let bh = baseSide * 0.046 * CGFloat(blushW.scaleY)
            for sgn: CGFloat in [-1.0, 1.0] {
                let lx = sgn * baseSide * 0.132 * CGFloat(headW.scaleX)
                let cx = center.x + CGFloat(blushW.x) * baseSide + lx * bc
                let cy = center.y + CGFloat(blushW.y) * baseSide + lx * bs
                var cheekCtx = blushCtx
                cheekCtx.translateBy(x: cx, y: cy)
                cheekCtx.rotate(by: .degrees(blushW.rotationDeg))
                cheekCtx.fill(
                    Path(ellipseIn: CGRect(x: -bw * 0.5, y: -bh * 0.5, width: bw, height: bh)),
                    with: .color(PenguinMochiPalette.blushRose)
                )
            }
        }

        // 4b. Expressive eyes centered inside the airy white forehead arches
        let eRad = eyesW.rotationDeg * .pi / 180.0
        let ec = CGFloat(cos(eRad))
        let es = CGFloat(sin(eRad))
        let eyeHalfSpread = baseSide * 0.098 * CGFloat(eyesW.scaleX)
        let eyeStroke = max(1.5, baseSide * 0.0165)
        let openSquash = CGFloat(max(0.12, 1.0 - pose.blinkAmount * 0.88))
        let gazeDX = CGFloat(pose.gazeOffset.x) * baseSide * 0.015
        let gazeDY = CGFloat(pose.gazeOffset.y) * baseSide * 0.012

        for isLeft in [true, false] {
            let sgn: CGFloat = isLeft ? -1.0 : 1.0
            let ex = center.x + CGFloat(eyesW.x) * baseSide + sgn * eyeHalfSpread * ec
            let ey = center.y + CGFloat(eyesW.y) * baseSide + sgn * eyeHalfSpread * es
            var eyeCtx = context
            eyeCtx.translateBy(x: ex, y: ey)
            eyeCtx.rotate(by: .degrees(eyesW.rotationDeg))
            eyeCtx.scaleBy(x: CGFloat(eyesW.scaleX), y: CGFloat(eyesW.scaleY))

            switch pose.eyes {
            case .open, .focused:
                let ew = baseSide * (pose.eyes == .focused ? 0.043 : 0.046)
                let eh = baseSide * (pose.eyes == .focused ? 0.056 : 0.062) * openSquash
                let eyeRect = CGRect(x: -ew * 0.5 + gazeDX, y: -eh * 0.5 + gazeDY, width: ew, height: eh)
                eyeCtx.fill(Path(ellipseIn: eyeRect), with: .color(PenguinMochiPalette.eyeEspresso))
                if openSquash > 0.35 {
                    let cw = ew * 0.30
                    let ch = cw * min(1.0, openSquash * 1.15)
                    let cRect = CGRect(
                        x: gazeDX - ew * 0.22,
                        y: gazeDY - eh * 0.30,
                        width: cw,
                        height: ch
                    )
                    eyeCtx.fill(Path(ellipseIn: cRect), with: .color(PenguinMochiPalette.catchlightCream))
                }

            case .pleading:
                let ew = baseSide * 0.062
                let eh = baseSide * 0.070 * openSquash
                let eyeRect = CGRect(x: -ew * 0.5 + gazeDX, y: -eh * 0.5 + gazeDY, width: ew, height: eh)
                eyeCtx.fill(Path(ellipseIn: eyeRect), with: .color(PenguinMochiPalette.eyeEspresso))
                if openSquash > 0.35 {
                    let c1 = ew * 0.34
                    eyeCtx.fill(
                        Path(ellipseIn: CGRect(x: gazeDX - ew * 0.24, y: gazeDY - eh * 0.30, width: c1, height: c1)),
                        with: .color(PenguinMochiPalette.catchlightCream)
                    )
                    let c2 = ew * 0.17
                    eyeCtx.fill(
                        Path(ellipseIn: CGRect(x: gazeDX + ew * 0.08, y: gazeDY + eh * 0.08, width: c2, height: c2)),
                        with: .color(PenguinMochiPalette.catchlightCream.opacity(0.88))
                    )
                }

            case .happy, .bliss:
                let deep = (pose.eyes == .bliss)
                let aw = baseSide * (deep ? 0.035 : 0.032)
                let ah = baseSide * (deep ? 0.031 : 0.027)
                var arc = Path()
                arc.move(to: CGPoint(x: -aw, y: ah * 0.52))
                arc.addCurve(
                    to: CGPoint(x: aw, y: ah * 0.52),
                    control1: CGPoint(x: -aw * 0.55, y: -ah * 0.96),
                    control2: CGPoint(x: aw * 0.55, y: -ah * 0.96)
                )
                eyeCtx.stroke(
                    arc,
                    with: .color(PenguinMochiPalette.outlineInk),
                    style: StrokeStyle(lineWidth: eyeStroke, lineCap: .round)
                )

            case .blink:
                let aw = baseSide * 0.030
                let ah = baseSide * 0.012
                var arc = Path()
                arc.move(to: CGPoint(x: -aw, y: -ah * 0.3))
                arc.addQuadCurve(to: CGPoint(x: aw, y: -ah * 0.3), control: CGPoint(x: 0, y: ah))
                eyeCtx.stroke(
                    arc,
                    with: .color(PenguinMochiPalette.outlineInk),
                    style: StrokeStyle(lineWidth: eyeStroke * 0.92, lineCap: .round)
                )

            case .sleepy:
                eyeCtx.rotate(by: .degrees(isLeft ? 5.0 : -5.0))
                let aw = baseSide * 0.031
                let ah = baseSide * 0.015
                var arc = Path()
                arc.move(to: CGPoint(x: -aw, y: -ah * 0.25))
                arc.addQuadCurve(to: CGPoint(x: aw, y: -ah * 0.25), control: CGPoint(x: 0, y: ah))
                eyeCtx.stroke(
                    arc,
                    with: .color(PenguinMochiPalette.outlineInk),
                    style: StrokeStyle(lineWidth: eyeStroke * 0.95, lineCap: .round)
                )
            }
        }

        // 4c. Plump rounded-diamond honey beak + warm coral mouth + pastel-pink tongue
        var beakCtx = context
        beakCtx.translateBy(x: center.x + CGFloat(beakW.x) * baseSide, y: center.y + CGFloat(beakW.y) * baseSide)
        beakCtx.rotate(by: .degrees(beakW.rotationDeg))
        beakCtx.scaleBy(x: CGFloat(beakW.scaleX), y: CGFloat(beakW.scaleY))

        let kw = baseSide * 0.055
        let kh = baseSide * 0.052
        let bStroke = max(1.1, baseSide * 0.0102)

        switch pose.beak {
        case .smileOpen, .chomp:
            let openMult: CGFloat = (pose.beak == .chomp) ? 1.14 : 1.0
            let khOpen = kh * openMult

            var outerBeak = Path()
            outerBeak.move(to: CGPoint(x: 0, y: -0.54 * kh))
            outerBeak.addCurve(to: CGPoint(x: 0.98 * kw, y: 0.02 * khOpen), control1: CGPoint(x: 0.52 * kw, y: -0.52 * kh), control2: CGPoint(x: 0.98 * kw, y: -0.14 * kh))
            outerBeak.addCurve(to: CGPoint(x: 0, y: 0.98 * khOpen), control1: CGPoint(x: 0.98 * kw, y: 0.30 * khOpen), control2: CGPoint(x: 0.50 * kw, y: 0.96 * khOpen))
            outerBeak.addCurve(to: CGPoint(x: -0.98 * kw, y: 0.02 * khOpen), control1: CGPoint(x: -0.50 * kw, y: 0.96 * khOpen), control2: CGPoint(x: -0.98 * kw, y: 0.30 * khOpen))
            outerBeak.addCurve(to: CGPoint(x: 0, y: -0.54 * kh), control1: CGPoint(x: -0.98 * kw, y: -0.14 * kh), control2: CGPoint(x: -0.52 * kw, y: -0.52 * kh))
            outerBeak.closeSubpath()
            beakCtx.fill(outerBeak, with: .color(PenguinMochiPalette.beakGold))

            var mouth = Path()
            mouth.move(to: CGPoint(x: -0.74 * kw, y: 0.04 * khOpen))
            mouth.addCurve(to: CGPoint(x: 0.74 * kw, y: 0.04 * khOpen), control1: CGPoint(x: -0.25 * kw, y: 0.16 * khOpen), control2: CGPoint(x: 0.25 * kw, y: 0.16 * khOpen))
            mouth.addCurve(to: CGPoint(x: 0, y: 0.80 * khOpen), control1: CGPoint(x: 0.56 * kw, y: 0.64 * khOpen), control2: CGPoint(x: 0.25 * kw, y: 0.80 * khOpen))
            mouth.addCurve(to: CGPoint(x: -0.74 * kw, y: 0.04 * khOpen), control1: CGPoint(x: -0.25 * kw, y: 0.80 * khOpen), control2: CGPoint(x: -0.56 * kw, y: 0.64 * khOpen))
            mouth.closeSubpath()
            beakCtx.fill(mouth, with: .color(PenguinMochiPalette.mouthCoral))

            var tongue = Path()
            tongue.move(to: CGPoint(x: -0.46 * kw, y: 0.38 * khOpen))
            tongue.addCurve(to: CGPoint(x: 0.46 * kw, y: 0.38 * khOpen), control1: CGPoint(x: -0.18 * kw, y: 0.26 * khOpen), control2: CGPoint(x: 0.18 * kw, y: 0.26 * khOpen))
            tongue.addCurve(to: CGPoint(x: 0, y: 0.78 * khOpen), control1: CGPoint(x: 0.34 * kw, y: 0.68 * khOpen), control2: CGPoint(x: 0.17 * kw, y: 0.78 * khOpen))
            tongue.addCurve(to: CGPoint(x: -0.46 * kw, y: 0.38 * khOpen), control1: CGPoint(x: -0.17 * kw, y: 0.78 * khOpen), control2: CGPoint(x: -0.34 * kw, y: 0.68 * khOpen))
            tongue.closeSubpath()
            beakCtx.fill(tongue, with: .color(PenguinMochiPalette.tonguePink))

            beakCtx.stroke(mouth, with: .color(PenguinMochiPalette.beakInk), style: StrokeStyle(lineWidth: bStroke * 0.84, lineCap: .round, lineJoin: .round))
            beakCtx.stroke(outerBeak, with: .color(PenguinMochiPalette.beakInk), style: StrokeStyle(lineWidth: bStroke, lineCap: .round, lineJoin: .round))

        case .closed:
            var closedBeak = Path()
            closedBeak.move(to: CGPoint(x: 0, y: -0.44 * kh))
            closedBeak.addCurve(to: CGPoint(x: 0.96 * kw, y: 0.06 * kh), control1: CGPoint(x: 0.52 * kw, y: -0.42 * kh), control2: CGPoint(x: 0.96 * kw, y: -0.08 * kh))
            closedBeak.addCurve(to: CGPoint(x: 0, y: 0.58 * kh), control1: CGPoint(x: 0.96 * kw, y: 0.28 * kh), control2: CGPoint(x: 0.48 * kw, y: 0.56 * kh))
            closedBeak.addCurve(to: CGPoint(x: -0.96 * kw, y: 0.06 * kh), control1: CGPoint(x: -0.48 * kw, y: 0.56 * kh), control2: CGPoint(x: -0.96 * kw, y: 0.28 * kh))
            closedBeak.addCurve(to: CGPoint(x: 0, y: -0.44 * kh), control1: CGPoint(x: -0.96 * kw, y: -0.08 * kh), control2: CGPoint(x: -0.52 * kw, y: -0.42 * kh))
            closedBeak.closeSubpath()
            beakCtx.fill(closedBeak, with: .color(PenguinMochiPalette.beakGold))
            beakCtx.fill(
                Path(ellipseIn: CGRect(x: -0.36 * kw, y: -0.32 * kh, width: 0.72 * kw, height: 0.24 * kh)),
                with: .color(PenguinMochiPalette.beakHighlight)
            )
            beakCtx.stroke(closedBeak, with: .color(PenguinMochiPalette.beakInk), style: StrokeStyle(lineWidth: bStroke, lineCap: .round, lineJoin: .round))

            var smile = Path()
            smile.move(to: CGPoint(x: -0.82 * kw, y: 0.04 * kh))
            smile.addCurve(to: CGPoint(x: 0.82 * kw, y: 0.04 * kh), control1: CGPoint(x: -0.30 * kw, y: 0.24 * kh), control2: CGPoint(x: 0.30 * kw, y: 0.24 * kh))
            beakCtx.stroke(smile, with: .color(PenguinMochiPalette.beakInk), style: StrokeStyle(lineWidth: bStroke * 0.86, lineCap: .round))

        case .oMouth:
            let oRect = CGRect(x: -0.54 * kw, y: -0.36 * kh, width: 1.08 * kw, height: 1.02 * kh)
            let innerRect = oRect.insetBy(dx: 0.22 * kw, dy: 0.20 * kh)
            beakCtx.fill(Path(ellipseIn: oRect), with: .color(PenguinMochiPalette.beakGold))
            beakCtx.fill(Path(ellipseIn: innerRect), with: .color(PenguinMochiPalette.mouthCoral))
            beakCtx.stroke(Path(ellipseIn: oRect), with: .color(PenguinMochiPalette.beakInk), style: StrokeStyle(lineWidth: bStroke))
        }
    }
}

// MARK: - Front Tummy-Hugging Flippers Canvas (Strictly Clipped Inside Body Silhouette)

private struct PenguinFrontHugFlippersCanvas: View {
    let world: [PenguinBoneID: WorldBoneTransform]
    let baseSide: CGFloat
    let leftHugAlpha: Double
    let rightHugAlpha: Double
    let grainImage: UIImage?

    var body: some View {
        Canvas { context, canvasSize in
            let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
            let torsoW = world[.torso] ?? WorldBoneTransform(x: 0, y: 0.04, rotationDeg: 0, scaleX: 1, scaleY: 1)
            let headW = world[.head] ?? WorldBoneTransform(x: 0, y: -0.14, rotationDeg: 0, scaleX: 1, scaleY: 1)

            let outerStroke = max(1.4, baseSide * 0.0155)
            let bodyOuterPath = PenguinMochiSkinning.buildSkinnedClosedPath(
                cubics: PenguinMochiSkinning.outerCubics,
                torsoW: torsoW,
                headW: headW,
                center: center,
                baseSide: baseSide
            )

            let resolvedGrain = grainImage.map { context.resolve(Image(uiImage: $0)) }
            let texRect = CGRect(
                x: center.x - baseSide * 0.56,
                y: center.y - baseSide * 0.56,
                width: baseSide * 1.12,
                height: baseSide * 1.12
            )

            let crownPt = PenguinMochiSkinning.skinPoint((0, -0.38), torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
            let bottomPt = PenguinMochiSkinning.skinPoint((0, 0.34), torsoW: torsoW, headW: headW, center: center, baseSide: baseSide)
            let coatShading = GraphicsContext.Shading.linearGradient(
                Gradient(stops: [
                    .init(color: PenguinMochiPalette.coatTop, location: 0.0),
                    .init(color: PenguinMochiPalette.coatMid, location: 0.58),
                    .init(color: PenguinMochiPalette.coatHip, location: 1.0)
                ]),
                startPoint: crownPt,
                endPoint: bottomPt
            )

            var clipCtx = context
            clipCtx.clip(to: bodyOuterPath)

            for (isLeft, alpha, bone) in [(true, leftHugAlpha, PenguinBoneID.leftFlipper), (false, rightHugAlpha, PenguinBoneID.rightFlipper)] {
                guard alpha > 0.01, let fw = world[bone] else { continue }
                let wg = PenguinMochiSkinning.buildWingGeometry(
                    isLeft: isLeft,
                    flipperW: fw,
                    torsoW: torsoW,
                    headW: headW,
                    center: center,
                    baseSide: baseSide,
                    lengthMultiplier: 1.08
                )
                var wCtx = clipCtx
                wCtx.opacity = alpha
                wCtx.fill(wg.closedPath, with: coatShading)
                if let resolvedGrain {
                    var gCtx = wCtx
                    gCtx.clip(to: wg.closedPath)
                    gCtx.blendMode = .multiply
                    gCtx.opacity = alpha * 0.48
                    gCtx.draw(resolvedGrain, in: texRect)
                }
                wCtx.stroke(
                    wg.visibleOutlinePath,
                    with: .color(PenguinMochiPalette.outlineInk),
                    style: StrokeStyle(lineWidth: outerStroke, lineCap: .round, lineJoin: .round)
                )
            }
        }
    }
}
