import Foundation

// MARK: - Bone Hierarchy

public struct RigPoint: Equatable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public static let zero = RigPoint(x: 0, y: 0)

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public enum PenguinBoneID: String, CaseIterable, Codable, Hashable, Sendable {
    case root
    case pelvis
    case torso
    case leftFoot
    case rightFoot
    case leftFlipper
    case rightFlipper
    case head
    case eyes
    case beak
    case blush
    case headSocket
    case neckSocket
    case scarfNeck
    case scarfTail1
    case scarfTail2
    case bodySocket
    case handSocket
    case auraSocket

    public var parent: PenguinBoneID? {
        switch self {
        case .root: return nil
        case .pelvis: return .root
        case .leftFoot, .rightFoot, .torso: return .pelvis
        case .leftFlipper, .rightFlipper, .head, .neckSocket, .bodySocket: return .torso
        case .eyes, .beak, .blush, .headSocket: return .head
        case .scarfNeck: return .neckSocket
        case .scarfTail1: return .scarfNeck
        case .scarfTail2: return .scarfTail1
        case .handSocket: return .rightFlipper
        case .auraSocket: return .root
        }
    }

    /// Strict parent-before-child topological evaluation order for Forward Kinematics.
    public static let topologicalOrder: [PenguinBoneID] = [
        .root,
        .auraSocket,
        .pelvis,
        .leftFoot,
        .rightFoot,
        .torso,
        .leftFlipper,
        .rightFlipper,
        .handSocket,
        .bodySocket,
        .head,
        .eyes,
        .beak,
        .blush,
        .headSocket,
        .neckSocket,
        .scarfNeck,
        .scarfTail1,
        .scarfTail2
    ]

    /// Rest offset from parent bone in normalized rig units (1.0 == rig height, +x right, +y down).
    /// Root rests at `(0, 0.40)` so squash/stretch stays pinned on the cottage rug.
    public var restOffset: RigPoint {
        switch self {
        case .root:         return RigPoint(x: 0.00, y: 0.40)
        case .pelvis:       return RigPoint(x: 0.00, y: -0.14)
        case .leftFoot:     return RigPoint(x: -0.106, y: 0.058)
        case .rightFoot:    return RigPoint(x: 0.106, y: 0.058)
        case .torso:        return RigPoint(x: 0.00, y: -0.22)
        case .leftFlipper:  return RigPoint(x: -0.204, y: -0.076)
        case .rightFlipper: return RigPoint(x: 0.204, y: -0.076)
        case .head:         return RigPoint(x: 0.00, y: -0.18)
        case .eyes:         return RigPoint(x: 0.00, y: -0.056)
        case .beak:         return RigPoint(x: 0.00, y: -0.024)
        case .blush:        return RigPoint(x: 0.00, y: -0.010)
        case .headSocket:   return RigPoint(x: 0.00, y: -0.232)
        case .neckSocket:   return RigPoint(x: 0.00, y: -0.086)
        case .scarfNeck:    return RigPoint(x: 0.00, y: 0.00)
        case .scarfTail1:   return RigPoint(x: 0.108, y: 0.022)
        case .scarfTail2:   return RigPoint(x: 0.000, y: 0.088)
        case .bodySocket:   return RigPoint(x: 0.00, y: 0.082)
        case .handSocket:   return RigPoint(x: 0.032, y: 0.088)
        case .auraSocket:   return RigPoint(x: 0.00, y: -0.44)
        }
    }
}

// MARK: - Transforms & Expressions

public struct BoneTransform: Equatable, Codable, Sendable {
    public var dx: Double
    public var dy: Double
    public var rotationDeg: Double
    public var scaleX: Double
    public var scaleY: Double

    public static let identity = BoneTransform()

    public init(
        dx: Double = 0,
        dy: Double = 0,
        rotationDeg: Double = 0,
        scaleX: Double = 1,
        scaleY: Double = 1
    ) {
        self.dx = dx
        self.dy = dy
        self.rotationDeg = rotationDeg
        self.scaleX = scaleX
        self.scaleY = scaleY
    }

    public func blended(to other: BoneTransform, t: Double) -> BoneTransform {
        let u = min(1, max(0, t))
        return BoneTransform(
            dx: dx + (other.dx - dx) * u,
            dy: dy + (other.dy - dy) * u,
            rotationDeg: rotationDeg + (other.rotationDeg - rotationDeg) * u,
            scaleX: scaleX + (other.scaleX - scaleX) * u,
            scaleY: scaleY + (other.scaleY - scaleY) * u
        )
    }

    public func combined(with overlay: BoneTransform) -> BoneTransform {
        BoneTransform(
            dx: dx + overlay.dx,
            dy: dy + overlay.dy,
            rotationDeg: rotationDeg + overlay.rotationDeg,
            scaleX: scaleX * overlay.scaleX,
            scaleY: scaleY * overlay.scaleY
        )
    }
}

public struct WorldBoneTransform: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var rotationDeg: Double
    public var scaleX: Double
    public var scaleY: Double

    public init(x: Double, y: Double, rotationDeg: Double, scaleX: Double, scaleY: Double) {
        self.x = x
        self.y = y
        self.rotationDeg = rotationDeg
        self.scaleX = scaleX
        self.scaleY = scaleY
    }
}

public enum EyeExpression: String, CaseIterable, Codable, Sendable {
    case open
    case happy
    case blink
    case sleepy
    case bliss
    case focused
    case pleading

    /// Whether autonomous natural blinking should temporarily close the eyes.
    public var allowsAutonomousBlink: Bool {
        switch self {
        case .open, .focused, .pleading:
            return true
        case .happy, .blink, .sleepy, .bliss:
            return false
        }
    }
}

public enum BeakExpression: String, CaseIterable, Codable, Sendable {
    case closed
    case smileOpen
    case chomp
    case oMouth
}

public enum PenguinAnimState: String, CaseIterable, Codable, Sendable {
    case idle
    case walking
    case waving
    case happyBounce
    case eating
    case pettedBliss
    case sleepyNod
    case hungryPlead
    case writing
    case shopkeeper
    case royalPose
    case draggedDangle

    public static func from(pose: PenguinPose) -> PenguinAnimState {
        switch pose {
        case .idle: return .idle
        case .happy: return .happyBounce
        case .eating: return .eating
        case .hungry: return .hungryPlead
        case .petted: return .pettedBliss
        case .sleepy: return .sleepyNod
        case .waving: return .waving
        case .writing: return .writing
        case .cheer: return .happyBounce
        case .reading: return .idle
        case .backpack: return .walking
        }
    }

    public static func from(mood: PenguinMood) -> PenguinAnimState {
        switch mood {
        case .calm, .happy, .cozy: return .idle
        case .hungry: return .hungryPlead
        case .sleepy: return .sleepyNod
        case .excited: return .happyBounce
        }
    }

    /// Fallback static sticker texture key for seamless colored-pencil rendering
    /// if modular `rig_penguin_*` textures are not yet loaded.
    public var fallbackStickerKey: String {
        switch self {
        case .idle: return "stk_penguin_idle"
        case .walking: return "stk_penguin_backpack"
        case .waving: return "stk_penguin_waving"
        case .happyBounce: return "stk_penguin_cheer"
        case .eating: return "stk_penguin_eating"
        case .pettedBliss: return "stk_penguin_petted"
        case .sleepyNod: return "stk_penguin_sleepy"
        case .hungryPlead: return "stk_penguin_hungry"
        case .writing: return "stk_penguin_writing"
        case .shopkeeper: return "stk_penguin_waving"
        case .royalPose: return "stk_penguin_happy"
        case .draggedDangle: return "stk_penguin_happy"
        }
    }
}

public struct RigPose: Equatable, Sendable {
    public var bones: [PenguinBoneID: BoneTransform]
    public var eyes: EyeExpression
    public var beak: BeakExpression
    /// 0.0 (fully open) ... 1.0 (fully closed blink).
    public var blinkAmount: Double
    /// 0.0 ... 1.5 rosy blush warmth multiplier.
    public var blushIntensity: Double
    /// Ground shadow horizontal scale derived from bounce height & squash.
    public var shadowScale: Double
    /// Normalized gaze offset (-1...1, -1...1) for eye pupil tracking.
    public var gazeOffset: RigPoint

    public init(
        bones: [PenguinBoneID: BoneTransform] = [:],
        eyes: EyeExpression = .open,
        beak: BeakExpression = .closed,
        blinkAmount: Double = 0,
        blushIntensity: Double = 0.85,
        shadowScale: Double = 1.0,
        gazeOffset: RigPoint = .zero
    ) {
        self.bones = bones
        self.eyes = eyes
        self.beak = beak
        self.blinkAmount = min(1, max(0, blinkAmount))
        self.blushIntensity = max(0, blushIntensity)
        self.shadowScale = max(0.25, shadowScale)
        self.gazeOffset = gazeOffset
    }

    public static let rest = RigPose()

    public func transform(for bone: PenguinBoneID) -> BoneTransform {
        bones[bone] ?? .identity
    }

    public mutating func set(_ bone: PenguinBoneID, _ transform: BoneTransform) {
        bones[bone] = transform
    }
}

// MARK: - Forward Kinematics Evaluator

public enum SkeletonFK {
    public static func evaluateWorldTransforms(for pose: RigPose) -> [PenguinBoneID: WorldBoneTransform] {
        var world: [PenguinBoneID: WorldBoneTransform] = [:]
        world.reserveCapacity(PenguinBoneID.allCases.count)

        for bone in PenguinBoneID.topologicalOrder {
            let local = pose.transform(for: bone)
            let rest = bone.restOffset
            let lx = rest.x + local.dx
            let ly = rest.y + local.dy

            if let parentID = bone.parent, let parent = world[parentID] {
                let rad = parent.rotationDeg * .pi / 180.0
                let cosR = cos(rad)
                let sinR = sin(rad)
                let sx = lx * parent.scaleX
                let sy = ly * parent.scaleY
                let rx = sx * cosR - sy * sinR
                let ry = sx * sinR + sy * cosR
                world[bone] = WorldBoneTransform(
                    x: parent.x + rx,
                    y: parent.y + ry,
                    rotationDeg: parent.rotationDeg + local.rotationDeg,
                    scaleX: parent.scaleX * local.scaleX,
                    scaleY: parent.scaleY * local.scaleY
                )
            } else {
                world[bone] = WorldBoneTransform(
                    x: lx,
                    y: ly,
                    rotationDeg: local.rotationDeg,
                    scaleX: local.scaleX,
                    scaleY: local.scaleY
                )
            }
        }
        return world
    }
}

// MARK: - 2-Bone Damped Spring Physics

public struct SpringBoneState: Equatable, Sendable {
    public var angle1Deg: Double
    public var velocity1Deg: Double
    public var angle2Deg: Double
    public var velocity2Deg: Double

    /// Positive stretches vertically, negative squashes onto rug.
    public var squashOffset: Double
    public var squashVelocity: Double

    /// Smoothly damped gaze coordinates (-1...1).
    public var gazeX: Double
    public var gazeY: Double

    public init(
        angle1Deg: Double = 0,
        velocity1Deg: Double = 0,
        angle2Deg: Double = 0,
        velocity2Deg: Double = 0,
        squashOffset: Double = 0,
        squashVelocity: Double = 0,
        gazeX: Double = 0,
        gazeY: Double = 0
    ) {
        self.angle1Deg = angle1Deg
        self.velocity1Deg = velocity1Deg
        self.angle2Deg = angle2Deg
        self.velocity2Deg = velocity2Deg
        self.squashOffset = squashOffset
        self.squashVelocity = squashVelocity
        self.gazeX = gazeX
        self.gazeY = gazeY
    }

    public mutating func triggerSquashImpulse(_ impulse: Double) {
        squashVelocity += impulse
    }

    public mutating func triggerScarfImpulse(_ angularVelocityDeg: Double) {
        velocity1Deg += angularVelocityDeg
        velocity2Deg += angularVelocityDeg * 0.65
    }

    /// Advances the coupled 2-bone scarf spring, body squash spring, and gaze tracker.
    public mutating func step(
        dt rawDT: Double,
        horizontalAccel: Double = 0,
        verticalAccel: Double = 0,
        windDeg: Double = 0,
        targetGaze: RigPoint = .zero
    ) {
        guard rawDT > 0 else { return }
        let clampedDT = min(0.1, rawDT)
        let substeps = max(1, Int(ceil(clampedDT / (1.0 / 120.0))))
        let h = clampedDT / Double(substeps)

        // Tuned plush mochi spring constants for warm hand-animated secondary motion
        let k1 = 92.0
        let c1 = 9.6
        let k2 = 68.0
        let c2 = 8.2
        let kSquash = 185.0
        let cSquash = 12.8
        let gazeSpeed = 9.2

        let clampedTargetX = min(1.0, max(-1.0, targetGaze.x))
        let clampedTargetY = min(1.0, max(-1.0, targetGaze.y))

        for _ in 0..<substeps {
            // Scarf tail bone 1 responds to horizontal inertia + wind
            let rest1 = windDeg - horizontalAccel * 18.0
            let acc1 = -k1 * (angle1Deg - rest1) - c1 * velocity1Deg
            velocity1Deg += acc1 * h
            angle1Deg += velocity1Deg * h
            angle1Deg = min(55.0, max(-55.0, angle1Deg))

            // Scarf tail bone 2 follows bone 1 with whip coupling
            let rest2 = windDeg * 0.55 - velocity1Deg * 0.14 - horizontalAccel * 12.0
            let acc2 = -k2 * (angle2Deg - rest2) - c2 * velocity2Deg
            velocity2Deg += acc2 * h
            angle2Deg += velocity2Deg * h
            angle2Deg = min(65.0, max(-65.0, angle2Deg))

            // Body squash-and-stretch spring
            let targetSquash = min(0.16, max(-0.16, -verticalAccel * 0.06))
            let accS = -kSquash * (squashOffset - targetSquash) - cSquash * squashVelocity
            squashVelocity += accS * h
            squashOffset += squashVelocity * h
            squashOffset = min(0.24, max(-0.24, squashOffset))

            // Smooth exponential gaze tracking
            let gazeAlpha = min(1.0, h * gazeSpeed)
            gazeX += (clampedTargetX - gazeX) * gazeAlpha
            gazeY += (clampedTargetY - gazeY) * gazeAlpha
        }
    }

    public func apply(to pose: inout RigPose) {
        // 1. Scarf 2-bone trailing chain
        var s1 = pose.transform(for: .scarfTail1)
        s1.rotationDeg += angle1Deg
        pose.set(.scarfTail1, s1)

        var s2 = pose.transform(for: .scarfTail2)
        s2.rotationDeg += angle2Deg
        pose.set(.scarfTail2, s2)

        // 2. Volume-preserving root squash-and-stretch
        if abs(squashOffset) > 0.0001 {
            var root = pose.transform(for: .root)
            let sy = max(0.72, min(1.28, 1.0 + squashOffset))
            let sx = 1.0 / sqrt(sy)
            root.scaleY *= sy
            root.scaleX *= sx
            pose.set(.root, root)
            pose.shadowScale = max(0.3, pose.shadowScale * sx)
        }

        // 3. Gaze tracking head & eye follow
        if abs(gazeX) > 0.001 || abs(gazeY) > 0.001 {
            var head = pose.transform(for: .head)
            head.rotationDeg += gazeX * 7.5
            head.dx += gazeX * 0.018
            head.dy += gazeY * 0.014
            pose.set(.head, head)

            var eyes = pose.transform(for: .eyes)
            eyes.dx += gazeX * 0.014
            eyes.dy += gazeY * 0.010
            pose.set(.eyes, eyes)

            pose.gazeOffset = RigPoint(x: gazeX, y: gazeY)
        }
    }
}

// MARK: - Procedural / Keyframed Clip Evaluator

public enum SkeletonClipEvaluator {
    public static let blinkDurationSeconds: Double = 0.14
    public static let minBlinkIntervalSeconds: Double = 2.8
    public static let maxBlinkIntervalSeconds: Double = 5.5

    /// Deterministic natural blink envelope (`0` open ... `1` closed).
    /// Intervals between consecutive blinks are strictly within `[2.8, 5.5]` seconds,
    /// each blink lasting `0.14` seconds.
    public static func blinkFactor(at time: Double, seed: UInt64 = 0x5049_5032) -> Double {
        let period = (minBlinkIntervalSeconds + maxBlinkIntervalSeconds) * 0.5 // 4.15s
        let halfJitter = (maxBlinkIntervalSeconds - minBlinkIntervalSeconds) * 0.25 // 0.675s
        let baseIndex = Int64(floor(time / period))

        for offset in (-1)...1 {
            let k = baseIndex + Int64(offset)
            let u = unitHash(seed: seed, index: k) // 0...1
            let blinkStart = Double(k) * period + (u * 2.0 - 1.0) * halfJitter
            let elapsed = time - blinkStart
            if elapsed >= 0 && elapsed <= blinkDurationSeconds {
                let phase = elapsed / blinkDurationSeconds
                return sin(phase * .pi)
            }
        }
        return 0
    }

    /// Evaluates a smooth continuous pose for any `PenguinAnimState` at time `t` (seconds).
    public static func evaluate(
        state: PenguinAnimState,
        time t: Double,
        enableBlink: Bool = true,
        blinkSeed: UInt64 = 0x5049_5032
    ) -> RigPose {
        var pose: RigPose
        switch state {
        case .idle:
            pose = evaluateIdle(t: t)
        case .walking:
            pose = evaluateWalking(t: t)
        case .waving:
            pose = evaluateWaving(t: t)
        case .happyBounce:
            pose = evaluateHappyBounce(t: t)
        case .eating:
            pose = evaluateEating(t: t)
        case .pettedBliss:
            pose = evaluatePettedBliss(t: t)
        case .sleepyNod:
            pose = evaluateSleepyNod(t: t)
        case .hungryPlead:
            pose = evaluateHungryPlead(t: t)
        case .writing:
            pose = evaluateWriting(t: t)
        case .shopkeeper:
            pose = evaluateShopkeeper(t: t)
        case .royalPose:
            pose = evaluateRoyalPose(t: t)
        case .draggedDangle:
            pose = evaluateDraggedDangle(t: t)
        }

        if enableBlink && pose.eyes.allowsAutonomousBlink {
            let factor = blinkFactor(at: t, seed: blinkSeed)
            pose.blinkAmount = max(pose.blinkAmount, factor)
            if factor >= 0.55 {
                pose.eyes = .blink
            }
        }
        return pose
    }

    /// Smooth crossfade blend between two evaluated poses (`progress` in `0...1`).
    public static func blend(
        from: RigPose,
        to: RigPose,
        progress: Double,
        eased: Bool = true
    ) -> RigPose {
        let clamped = min(1.0, max(0.0, progress))
        let u = eased ? (clamped * clamped * (3.0 - 2.0 * clamped)) : clamped

        var bones: [PenguinBoneID: BoneTransform] = [:]
        bones.reserveCapacity(PenguinBoneID.allCases.count)
        for bone in PenguinBoneID.allCases {
            let a = from.transform(for: bone)
            let b = to.transform(for: bone)
            if a != .identity || b != .identity {
                bones[bone] = a.blended(to: b, t: u)
            }
        }

        return RigPose(
            bones: bones,
            eyes: u < 0.5 ? from.eyes : to.eyes,
            beak: u < 0.5 ? from.beak : to.beak,
            blinkAmount: from.blinkAmount + (to.blinkAmount - from.blinkAmount) * u,
            blushIntensity: from.blushIntensity + (to.blushIntensity - from.blushIntensity) * u,
            shadowScale: from.shadowScale + (to.shadowScale - from.shadowScale) * u,
            gazeOffset: RigPoint(
                x: from.gazeOffset.x + (to.gazeOffset.x - from.gazeOffset.x) * u,
                y: from.gazeOffset.y + (to.gazeOffset.y - from.gazeOffset.y) * u
            )
        )
    }

    /// Calm static rest pose for reduced-motion / quiet-mode / static PDF export snapshots.
    public static func staticPose(for state: PenguinAnimState) -> RigPose {
        switch state {
        case .waving:
            return evaluate(state: .waving, time: 0.25, enableBlink: false)
        case .happyBounce:
            return evaluate(state: .happyBounce, time: 0.0, enableBlink: false)
        case .eating:
            return evaluate(state: .eating, time: 0.12, enableBlink: false)
        case .writing:
            return evaluate(state: .writing, time: 0.3, enableBlink: false)
        case .shopkeeper:
            return evaluate(state: .shopkeeper, time: 0.2, enableBlink: false)
        case .royalPose:
            return evaluate(state: .royalPose, time: 0.2, enableBlink: false)
        default:
            return evaluate(state: state, time: 0.0, enableBlink: false)
        }
    }

    // MARK: - Individual Animation Clips (12 States — Baby-Schema Kawaii Acting)

    private static func smoothPulse(_ x: Double, start: Double, end: Double, feather: Double) -> Double {
        guard x > start && x < end else { return 0 }
        let rampIn = min(1.0, max(0.0, (x - start) / max(0.001, feather)))
        let rampOut = min(1.0, max(0.0, (end - x) / max(0.001, feather)))
        let u = min(rampIn, rampOut)
        return u * u * (3.0 - 2.0 * u)
    }

    private static func evaluateIdle(t: Double) -> RigPose {
        // Multi-harmonic organic breathing + gentle weight shift + overlapping head follow-through
        let breath = sin(t * (2.0 * .pi / 3.4))
        let sway = sin(t * (2.0 * .pi / 5.2))
        let headLag = sin((t - 0.52) * (2.0 * .pi / 5.2))
        let microRock = sin(t * (2.0 * .pi / 2.6)) * 0.35

        // Periodic endearing micro-moments every 6.8s (strictly 0 around t = 0..2.5s so static/blend tests stay open-eyed):
        // - Warm happy crescent smile + cheerful wing lift matching stk_penguin_idle.png!
        let rawCycle = (t / 6.8).truncatingRemainder(dividingBy: 1.0)
        let norm = rawCycle < 0 ? rawCycle + 1.0 : rawCycle
        let smileMoment = smoothPulse(norm, start: 0.44, end: 0.86, feather: 0.07)
        let flutterMoment = smoothPulse(norm, start: 0.24, end: 0.38, feather: 0.05)
        let patWave = sin(t * (2.0 * .pi / 0.48)) * flutterMoment

        var pose = RigPose(
            eyes: smileMoment > 0.48 ? .happy : .open,
            beak: smileMoment > 0.56 ? .smileOpen : .closed,
            blushIntensity: 0.96 + 0.06 * breath + 0.20 * smileMoment,
            shadowScale: 1.0 - 0.022 * breath
        )
        pose.set(.root, BoneTransform(
            dy: -smileMoment * 0.010,
            scaleX: 1.0 + smileMoment * 0.014 - breath * 0.010,
            scaleY: 1.0 - smileMoment * 0.010 + breath * 0.018
        ))
        pose.set(.pelvis, BoneTransform(
            dx: sway * 0.009,
            dy: -breath * 0.005
        ))
        pose.set(.torso, BoneTransform(
            rotationDeg: sway * 1.9 + microRock * 0.7,
            scaleX: 1.0 - breath * 0.011,
            scaleY: 1.0 + breath * 0.018
        ))
        pose.set(.head, BoneTransform(
            dx: headLag * 0.004,
            dy: -breath * 0.005 + smileMoment * 0.004,
            rotationDeg: headLag * 3.2 + smileMoment * 5.2
        ))
        // Symmetric open baby-penguin wings that lift cheerfully during happy smile moments (matches stk_penguin_idle.png!)
        pose.set(.leftFlipper, BoneTransform(
            rotationDeg: 44.0 + breath * 4.2 + patWave * 10.0 + smileMoment * 68.0
        ))
        pose.set(.rightFlipper, BoneTransform(
            rotationDeg: -44.0 - breath * 4.2 - patWave * 10.0 - smileMoment * 68.0
        ))
        pose.set(.leftFoot, BoneTransform(
            rotationDeg: 13.0 + sway * 2.2
        ))
        pose.set(.rightFoot, BoneTransform(
            rotationDeg: -13.0 + sway * 2.2
        ))
        pose.set(.scarfTail1, BoneTransform(
            rotationDeg: -sway * 4.2 - smileMoment * 3.0
        ))
        pose.set(.scarfTail2, BoneTransform(
            rotationDeg: -headLag * 5.4
        ))
        return pose
    }

    private static func evaluateWalking(t: Double) -> RigPose {
        let omega = 2.0 * .pi / 0.68
        let phase = t * omega
        let stride = sin(phase)
        let doubleBounce = abs(sin(phase))
        let leftLift = max(0.0, sin(phase))
        let rightLift = max(0.0, -sin(phase))

        var pose = RigPose(
            eyes: .happy,
            beak: .closed,
            blushIntensity: 0.98,
            shadowScale: 1.0 - doubleBounce * 0.07
        )
        pose.set(.root, BoneTransform(
            dy: -doubleBounce * 0.026,
            scaleX: 1.0 + (1.0 - doubleBounce) * 0.032,
            scaleY: 1.0 - (1.0 - doubleBounce) * 0.026
        ))
        pose.set(.pelvis, BoneTransform(
            dx: stride * 0.026,
            rotationDeg: stride * 3.2
        ))
        pose.set(.torso, BoneTransform(
            rotationDeg: stride * 5.2,
            scaleY: 1.0 + doubleBounce * 0.020
        ))
        // Cute baby-penguin waddle head counter-balance with slight lag
        pose.set(.head, BoneTransform(
            dy: -doubleBounce * 0.009,
            rotationDeg: -stride * 3.8
        ))
        pose.set(.leftFoot, BoneTransform(
            dx: -cos(phase) * 0.020,
            dy: -leftLift * 0.016,
            rotationDeg: leftLift * 15.0
        ))
        pose.set(.rightFoot, BoneTransform(
            dx: cos(phase) * 0.020,
            dy: -rightLift * 0.016,
            rotationDeg: -rightLift * 15.0
        ))
        pose.set(.leftFlipper, BoneTransform(
            rotationDeg: 24.0 + stride * 14.0
        ))
        pose.set(.rightFlipper, BoneTransform(
            rotationDeg: -24.0 + stride * 14.0
        ))
        pose.set(.scarfTail1, BoneTransform(
            rotationDeg: -8.0 - stride * 7.5
        ))
        pose.set(.scarfTail2, BoneTransform(
            rotationDeg: -6.0 - cos(phase) * 9.5
        ))
        return pose
    }

    private static func evaluateWaving(t: Double) -> RigPose {
        let sway = sin(t * (2.0 * .pi / 1.35))
        let wave = sin(t * (2.0 * .pi / 0.42))
        let hop = abs(sin(t * (2.0 * .pi / 1.35)))

        var pose = RigPose(
            eyes: .happy,
            beak: .smileOpen,
            blushIntensity: 1.08,
            shadowScale: 1.0 - hop * 0.04
        )
        pose.set(.root, BoneTransform(
            dy: -hop * 0.020,
            scaleX: 1.0 - hop * 0.022,
            scaleY: 1.0 + hop * 0.030
        ))
        pose.set(.torso, BoneTransform(
            rotationDeg: -3.2 + sway * 3.0
        ))
        pose.set(.head, BoneTransform(
            dy: -hop * 0.006,
            rotationDeg: 6.0 + sway * 4.2
        ))
        // Relaxed baby flipper on left while right flipper waves high and cheerfully (matches stk_penguin_waving.png!)
        pose.set(.leftFlipper, BoneTransform(
            rotationDeg: 34.0 + sway * 5.0
        ))
        pose.set(.rightFlipper, BoneTransform(
            rotationDeg: -124.0 + wave * 18.0
        ))
        pose.set(.leftFoot, BoneTransform(rotationDeg: 13.0 + sway * 2.0))
        pose.set(.rightFoot, BoneTransform(rotationDeg: -13.0 + sway * 2.0))
        pose.set(.scarfTail1, BoneTransform(
            rotationDeg: -sway * 7.0
        ))
        pose.set(.scarfTail2, BoneTransform(
            rotationDeg: -wave * 5.0
        ))
        return pose
    }

    private static func evaluateHappyBounce(t: Double) -> RigPose {
        let cycle = (t / 0.94).truncatingRemainder(dividingBy: 1.0)
        let norm = cycle < 0 ? cycle + 1.0 : cycle
        // Soft plush anticipation -> buoyant hop -> squishy landing
        let jumpHeight: Double
        let scaleY: Double
        if norm < 0.18 {
            let u = norm / 0.18
            jumpHeight = 0
            scaleY = 1.0 - 0.10 * sin(u * .pi * 0.5)
        } else if norm < 0.74 {
            let u = (norm - 0.18) / 0.56
            jumpHeight = sin(u * .pi)
            scaleY = 1.0 + 0.085 * sin(u * .pi)
        } else {
            let u = (norm - 0.74) / 0.26
            jumpHeight = 0
            scaleY = 1.0 - 0.085 * sin(u * .pi)
        }
        let scaleX = 1.0 / sqrt(scaleY)
        let tilt = sin(norm * 2.0 * .pi)

        var pose = RigPose(
            eyes: .happy,
            beak: .smileOpen,
            blushIntensity: 1.20,
            shadowScale: 1.0 - jumpHeight * 0.20
        )
        pose.set(.root, BoneTransform(
            dy: -jumpHeight * 0.088,
            scaleX: scaleX,
            scaleY: scaleY
        ))
        pose.set(.torso, BoneTransform(
            rotationDeg: tilt * 3.5
        ))
        pose.set(.head, BoneTransform(
            dy: -jumpHeight * 0.014,
            rotationDeg: -tilt * 5.2
        ))
        // Both chubby flippers lift up happily like concept_02_home.jpg!
        pose.set(.leftFlipper, BoneTransform(
            rotationDeg: 82.0 + jumpHeight * 38.0
        ))
        pose.set(.rightFlipper, BoneTransform(
            rotationDeg: -82.0 - jumpHeight * 38.0
        ))
        pose.set(.leftFoot, BoneTransform(
            dy: jumpHeight * 0.018,
            rotationDeg: jumpHeight * 12.0
        ))
        pose.set(.rightFoot, BoneTransform(
            dy: jumpHeight * 0.018,
            rotationDeg: -jumpHeight * 12.0
        ))
        pose.set(.blush, BoneTransform(scaleX: 1.16, scaleY: 1.16))
        pose.set(.scarfTail1, BoneTransform(rotationDeg: -jumpHeight * 16.0))
        pose.set(.scarfTail2, BoneTransform(rotationDeg: -jumpHeight * 12.0))
        return pose
    }

    private static func evaluateEating(t: Double) -> RigPose {
        let chompPhase = sin(t * (2.0 * .pi / 0.42))
        let sway = sin(t * (2.0 * .pi / 1.25))
        let isOpen = chompPhase > 0.15

        var pose = RigPose(
            eyes: .happy,
            beak: isOpen ? .chomp : .closed,
            blushIntensity: 1.18 + 0.10 * max(0, chompPhase),
            shadowScale: 1.02
        )
        pose.set(.root, BoneTransform(
            dy: -max(0, chompPhase) * 0.008,
            scaleX: 1.015 + 0.018 * chompPhase,
            scaleY: 0.985 - 0.016 * chompPhase
        ))
        pose.set(.torso, BoneTransform(
            rotationDeg: sway * 3.4
        ))
        pose.set(.head, BoneTransform(
            dy: 0.012 + 0.010 * chompPhase,
            rotationDeg: sway * 5.0 + chompPhase * 2.8
        ))
        pose.set(.beak, BoneTransform(
            scaleX: 1.0 + 0.08 * max(0, chompPhase),
            scaleY: 1.0 + 0.20 * max(0, chompPhase)
        ))
        // Both chubby flippers tucked happily in front of his mouth/tummy holding the treat!
        pose.set(.leftFlipper, BoneTransform(
            rotationDeg: -32.0 - chompPhase * 8.0
        ))
        pose.set(.rightFlipper, BoneTransform(
            rotationDeg: 32.0 + chompPhase * 8.0
        ))
        pose.set(.leftFoot, BoneTransform(rotationDeg: 13.0))
        pose.set(.rightFoot, BoneTransform(rotationDeg: -13.0))
        return pose
    }

    private static func evaluatePettedBliss(t: Double) -> RigPose {
        let sway = sin(t * (2.0 * .pi / 1.65))
        let purr = sin(t * (2.0 * .pi / 0.22))

        var pose = RigPose(
            eyes: .bliss,
            beak: .closed,
            blushIntensity: 1.35,
            shadowScale: 1.06
        )
        pose.set(.root, BoneTransform(
            scaleX: 1.065 + purr * 0.007,
            scaleY: 0.940 - purr * 0.006
        ))
        pose.set(.torso, BoneTransform(
            rotationDeg: sway * 4.5
        ))
        pose.set(.head, BoneTransform(
            dy: 0.024,
            rotationDeg: sway * 8.5,
            scaleX: 1.02,
            scaleY: 0.97
        ))
        pose.set(.blush, BoneTransform(scaleX: 1.25, scaleY: 1.20))
        pose.set(.leftFlipper, BoneTransform(
            rotationDeg: -26.0 + purr * 3.5
        ))
        pose.set(.rightFlipper, BoneTransform(
            rotationDeg: 26.0 - purr * 3.5
        ))
        pose.set(.leftFoot, BoneTransform(rotationDeg: 14.0))
        pose.set(.rightFoot, BoneTransform(rotationDeg: -14.0))
        return pose
    }

    private static func evaluateSleepyNod(t: Double) -> RigPose {
        let breath = sin(t * (2.0 * .pi / 4.2))
        let nodCycle = (t / 4.2).truncatingRemainder(dividingBy: 1.0)
        let norm = nodCycle < 0 ? nodCycle + 1.0 : nodCycle
        let droop: Double
        if norm < 0.76 {
            let u = norm / 0.76
            droop = u * u
        } else {
            let u = (norm - 0.76) / 0.24
            droop = max(0, 1.0 - sin(u * .pi * 0.5))
        }

        var pose = RigPose(
            eyes: .sleepy,
            beak: (breath > 0.78) ? .oMouth : .closed,
            blushIntensity: 0.78,
            shadowScale: 1.03
        )
        pose.set(.torso, BoneTransform(
            rotationDeg: droop * 3.0,
            scaleX: 1.015 - breath * 0.016,
            scaleY: 0.985 + breath * 0.026
        ))
        pose.set(.head, BoneTransform(
            dy: 0.014 + droop * 0.032,
            rotationDeg: droop * 9.5
        ))
        pose.set(.leftFlipper, BoneTransform(rotationDeg: -26.0 + breath * 2.5))
        pose.set(.rightFlipper, BoneTransform(rotationDeg: 26.0 - breath * 2.5))
        pose.set(.leftFoot, BoneTransform(rotationDeg: 12.0))
        pose.set(.rightFoot, BoneTransform(rotationDeg: -12.0))
        return pose
    }

    private static func evaluateHungryPlead(t: Double) -> RigPose {
        let sway = sin(t * (2.0 * .pi / 1.7))
        let pat = sin(t * (2.0 * .pi / 0.76))

        var pose = RigPose(
            eyes: .pleading,
            beak: sway > 0.25 ? .oMouth : .closed,
            blushIntensity: 0.84,
            shadowScale: 1.01
        )
        pose.set(.torso, BoneTransform(
            dy: 0.008,
            rotationDeg: sway * 4.2,
            scaleX: 1.02,
            scaleY: 0.98
        ))
        pose.set(.head, BoneTransform(
            dy: -0.006,
            rotationDeg: -sway * 8.0
        ))
        // Patting his round tummy gently!
        pose.set(.leftFlipper, BoneTransform(
            rotationDeg: -32.0 + pat * 8.0
        ))
        pose.set(.rightFlipper, BoneTransform(
            rotationDeg: 32.0 - pat * 8.0
        ))
        pose.set(.leftFoot, BoneTransform(rotationDeg: 12.0))
        pose.set(.rightFoot, BoneTransform(rotationDeg: -12.0))
        return pose
    }

    private static func evaluateWriting(t: Double) -> RigPose {
        let breath = sin(t * (2.0 * .pi / 3.4))
        // Scribble bursts with cute thoughtful head-tilt pauses (matches concept_04_editor.jpg!)
        let burstWindow = sin(t * (2.0 * .pi / 2.8))
        let isThinking = burstWindow < -0.35
        let scribbleAmp = isThinking ? 0.12 : 1.0
        let scribble = sin(t * (2.0 * .pi / 0.30)) * scribbleAmp
        let footSwing = sin(t * (2.0 * .pi / 1.9))

        var pose = RigPose(
            eyes: isThinking ? .happy : .focused,
            beak: .closed,
            blushIntensity: 0.96,
            shadowScale: 0.96
        )
        pose.set(.torso, BoneTransform(
            rotationDeg: -1.8 + breath * 1.2,
            scaleX: 1.0 - breath * 0.010,
            scaleY: 1.0 + breath * 0.016
        ))
        pose.set(.head, BoneTransform(
            dy: 0.012,
            rotationDeg: (isThinking ? 5.5 : -4.8) + scribble * 1.8
        ))
        // Left flipper cradles the spiral notepad, right flipper scribbles with the cedar pencil!
        pose.set(.leftFlipper, BoneTransform(
            rotationDeg: -34.0 + breath * 2.2
        ))
        pose.set(.rightFlipper, BoneTransform(
            rotationDeg: 36.0 + scribble * 12.0
        ))
        pose.set(.handSocket, BoneTransform(
            dx: -0.14 + scribble * 0.014,
            dy: 0.04 + abs(scribble) * 0.008,
            rotationDeg: -12.0 + scribble * 8.0
        ))
        pose.set(.leftFoot, BoneTransform(
            rotationDeg: 6.0 + footSwing * 6.0
        ))
        pose.set(.rightFoot, BoneTransform(
            rotationDeg: -6.0 - footSwing * 6.0
        ))
        return pose
    }

    private static func evaluateShopkeeper(t: Double) -> RigPose {
        let sway = sin(t * (2.0 * .pi / 1.9))
        let bounce = abs(sin(t * (2.0 * .pi / 1.9)))
        let wave = sin(t * (2.0 * .pi / 0.68))

        var pose = RigPose(
            eyes: .happy,
            beak: .smileOpen,
            blushIntensity: 1.12,
            shadowScale: 1.0 - bounce * 0.04
        )
        pose.set(.root, BoneTransform(
            dy: -bounce * 0.020,
            scaleX: 1.0 - bounce * 0.015,
            scaleY: 1.0 + bounce * 0.024
        ))
        pose.set(.torso, BoneTransform(
            rotationDeg: sway * 3.4
        ))
        pose.set(.head, BoneTransform(
            dy: -bounce * 0.005,
            rotationDeg: -sway * 5.2
        ))
        // Both chubby flippers raised high in a cheerful welcoming wave (matches concept_05_shop.jpg!)
        pose.set(.leftFlipper, BoneTransform(
            rotationDeg: 114.0 + wave * 14.0
        ))
        pose.set(.rightFlipper, BoneTransform(
            rotationDeg: -114.0 + wave * 14.0
        ))
        pose.set(.leftFoot, BoneTransform(rotationDeg: 13.0))
        pose.set(.rightFoot, BoneTransform(rotationDeg: -13.0))
        return pose
    }

    private static func evaluateRoyalPose(t: Double) -> RigPose {
        let breath = sin(t * (2.0 * .pi / 3.5))
        let wave = sin(t * (2.0 * .pi / 0.88))
        let poise = sin(t * (2.0 * .pi / 4.8))

        var pose = RigPose(
            eyes: .happy,
            beak: .smileOpen,
            blushIntensity: 1.08,
            shadowScale: 0.98
        )
        pose.set(.torso, BoneTransform(
            rotationDeg: poise * 2.4,
            scaleX: 1.0 - breath * 0.010,
            scaleY: 1.015 + breath * 0.018
        ))
        pose.set(.head, BoneTransform(
            dy: -0.006,
            rotationDeg: poise * 4.2
        ))
        // Matches concept_06_paywall.jpg: left flipper gently relaxed at side, right flipper waving warmly!
        pose.set(.leftFlipper, BoneTransform(
            rotationDeg: 22.0 + breath * 4.0
        ))
        pose.set(.rightFlipper, BoneTransform(
            rotationDeg: -118.0 + wave * 16.0
        ))
        pose.set(.headSocket, BoneTransform(
            dy: -breath * 0.004,
            rotationDeg: -poise * 1.2
        ))
        pose.set(.scarfTail1, BoneTransform(
            rotationDeg: -4.0 - poise * 4.5
        ))
        pose.set(.scarfTail2, BoneTransform(
            rotationDeg: -3.0 - wave * 3.5
        ))
        pose.set(.leftFoot, BoneTransform(rotationDeg: 13.0))
        pose.set(.rightFoot, BoneTransform(rotationDeg: -13.0))
        return pose
    }

    private static func evaluateDraggedDangle(t: Double) -> RigPose {
        let kick = sin(t * (2.0 * .pi / 0.24))
        let sway = sin(t * (2.0 * .pi / 0.85))

        var pose = RigPose(
            eyes: .open,
            beak: .oMouth,
            blushIntensity: 1.08,
            shadowScale: 0.55
        )
        pose.set(.root, BoneTransform(
            scaleX: 0.95,
            scaleY: 1.06
        ))
        pose.set(.pelvis, BoneTransform(
            rotationDeg: sway * 7.5
        ))
        pose.set(.torso, BoneTransform(
            rotationDeg: sway * 4.5
        ))
        pose.set(.head, BoneTransform(
            rotationDeg: -sway * 7.0
        ))
        pose.set(.leftFlipper, BoneTransform(
            rotationDeg: 95.0 + kick * 18.0
        ))
        pose.set(.rightFlipper, BoneTransform(
            rotationDeg: -95.0 + kick * 18.0
        ))
        pose.set(.leftFoot, BoneTransform(
            dy: 0.02 + kick * 0.026,
            rotationDeg: 14.0 + kick * 28.0
        ))
        pose.set(.rightFoot, BoneTransform(
            dy: 0.02 - kick * 0.026,
            rotationDeg: -14.0 + kick * 28.0
        ))
        pose.set(.scarfTail1, BoneTransform(rotationDeg: -sway * 15.0))
        pose.set(.scarfTail2, BoneTransform(rotationDeg: -sway * 17.0))
        return pose
    }

    // MARK: - Deterministic Hash

    private static func unitHash(seed: UInt64, index: Int64) -> Double {
        var z = seed ^ UInt64(bitPattern: index) &* 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z &>> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z &>> 27)) &* 0x94D0_49BB_1331_11EB
        z = z ^ (z &>> 31)
        return Double(z & 0x1F_FFFF_FFFF_FFFF) / Double(0x1F_FFFF_FFFF_FFFF)
    }
}
