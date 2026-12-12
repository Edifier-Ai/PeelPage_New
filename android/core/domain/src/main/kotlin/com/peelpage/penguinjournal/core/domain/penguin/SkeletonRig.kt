package com.peelpage.penguinjournal.core.domain.penguin

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

data class RigPoint(
    val x: Double,
    val y: Double
) {
    companion object {
        val zero = RigPoint(0.0, 0.0)
    }
}

enum class PenguinBoneID(val rawValue: String) {
    ROOT("root"),
    PELVIS("pelvis"),
    TORSO("torso"),
    LEFT_FOOT("leftFoot"),
    RIGHT_FOOT("rightFoot"),
    LEFT_FLIPPER("leftFlipper"),
    RIGHT_FLIPPER("rightFlipper"),
    HEAD("head"),
    EYES("eyes"),
    BEAK("beak"),
    BLUSH("blush"),
    HEAD_SOCKET("headSocket"),
    NECK_SOCKET("neckSocket"),
    SCARF_NECK("scarfNeck"),
    SCARF_TAIL_1("scarfTail1"),
    SCARF_TAIL_2("scarfTail2"),
    BODY_SOCKET("bodySocket"),
    HAND_SOCKET("handSocket"),
    AURA_SOCKET("auraSocket");

    val parent: PenguinBoneID?
        get() = when (this) {
            ROOT -> null
            PELVIS -> ROOT
            LEFT_FOOT, RIGHT_FOOT, TORSO -> PELVIS
            LEFT_FLIPPER, RIGHT_FLIPPER, HEAD, NECK_SOCKET, BODY_SOCKET -> TORSO
            EYES, BEAK, BLUSH, HEAD_SOCKET -> HEAD
            SCARF_NECK -> NECK_SOCKET
            SCARF_TAIL_1 -> SCARF_NECK
            SCARF_TAIL_2 -> SCARF_TAIL_1
            HAND_SOCKET -> RIGHT_FLIPPER
            AURA_SOCKET -> ROOT
        }

    val restOffset: RigPoint
        get() = when (this) {
            ROOT -> RigPoint(0.00, 0.40)
            PELVIS -> RigPoint(0.00, -0.14)
            LEFT_FOOT -> RigPoint(-0.106, 0.058)
            RIGHT_FOOT -> RigPoint(0.106, 0.058)
            TORSO -> RigPoint(0.00, -0.22)
            LEFT_FLIPPER -> RigPoint(-0.204, -0.076)
            RIGHT_FLIPPER -> RigPoint(0.204, -0.076)
            HEAD -> RigPoint(0.00, -0.18)
            EYES -> RigPoint(0.00, -0.056)
            BEAK -> RigPoint(0.00, -0.024)
            BLUSH -> RigPoint(0.00, -0.010)
            HEAD_SOCKET -> RigPoint(0.00, -0.232)
            NECK_SOCKET -> RigPoint(0.00, -0.086)
            SCARF_NECK -> RigPoint(0.00, 0.00)
            SCARF_TAIL_1 -> RigPoint(0.108, 0.022)
            SCARF_TAIL_2 -> RigPoint(0.000, 0.088)
            BODY_SOCKET -> RigPoint(0.00, 0.082)
            HAND_SOCKET -> RigPoint(0.032, 0.088)
            AURA_SOCKET -> RigPoint(0.00, -0.44)
        }

    companion object {
        val topologicalOrder: List<PenguinBoneID> = listOf(
            ROOT,
            AURA_SOCKET,
            PELVIS,
            LEFT_FOOT,
            RIGHT_FOOT,
            TORSO,
            LEFT_FLIPPER,
            RIGHT_FLIPPER,
            HAND_SOCKET,
            BODY_SOCKET,
            HEAD,
            EYES,
            BEAK,
            BLUSH,
            HEAD_SOCKET,
            NECK_SOCKET,
            SCARF_NECK,
            SCARF_TAIL_1,
            SCARF_TAIL_2
        )
    }
}

data class BoneTransform(
    val dx: Double = 0.0,
    val dy: Double = 0.0,
    val rotationDeg: Double = 0.0,
    val scaleX: Double = 1.0,
    val scaleY: Double = 1.0
) {
    fun blended(other: BoneTransform, t: Double): BoneTransform {
        val u = t.coerceIn(0.0, 1.0)
        return BoneTransform(
            dx = dx + (other.dx - dx) * u,
            dy = dy + (other.dy - dy) * u,
            rotationDeg = rotationDeg + (other.rotationDeg - rotationDeg) * u,
            scaleX = scaleX + (other.scaleX - scaleX) * u,
            scaleY = scaleY + (other.scaleY - scaleY) * u
        )
    }

    fun combined(overlay: BoneTransform): BoneTransform = BoneTransform(
        dx = dx + overlay.dx,
        dy = dy + overlay.dy,
        rotationDeg = rotationDeg + overlay.rotationDeg,
        scaleX = scaleX * overlay.scaleX,
        scaleY = scaleY * overlay.scaleY
    )

    companion object {
        val identity = BoneTransform()
    }
}

enum class EyeExpression(val allowsAutonomousBlink: Boolean) {
    OPEN(true),
    FOCUSED(true),
    PLEADING(true),
    HAPPY(false),
    BLINK(false),
    SLEEPY(false),
    BLISS(false)
}

enum class BeakExpression {
    CLOSED,
    SMILE_OPEN,
    CHOMP,
    O_MOUTH
}

data class WorldBoneTransform(
    val x: Double,
    val y: Double,
    val rotationDeg: Double,
    val scaleX: Double,
    val scaleY: Double
)

data class RigPose(
    val bones: Map<PenguinBoneID, BoneTransform> = emptyMap(),
    val eyes: EyeExpression = EyeExpression.OPEN,
    val beak: BeakExpression = BeakExpression.CLOSED,
    val blinkAmount: Double = 0.0,
    val blushIntensity: Double = 0.85,
    val shadowScale: Double = 1.0,
    val gazeOffset: RigPoint = RigPoint.zero
) {
    val clampedBlinkAmount: Double
        get() = blinkAmount.coerceIn(0.0, 1.0)

    val clampedBlushIntensity: Double
        get() = max(0.0, blushIntensity)

    val clampedShadowScale: Double
        get() = max(0.25, shadowScale)

    fun transform(bone: PenguinBoneID): BoneTransform =
        bones[bone] ?: BoneTransform.identity

    companion object {
        val rest = RigPose()
    }
}

object SkeletonFK {
    fun evaluateWorldTransforms(pose: RigPose): Map<PenguinBoneID, WorldBoneTransform> {
        val world = LinkedHashMap<PenguinBoneID, WorldBoneTransform>(PenguinBoneID.topologicalOrder.size)
        for (bone in PenguinBoneID.topologicalOrder) {
            val rest = bone.restOffset
            val local = pose.transform(bone)
            val lx = rest.x + local.dx
            val ly = rest.y + local.dy
            val parentBone = bone.parent
            if (parentBone == null) {
                world[bone] = WorldBoneTransform(
                    x = lx,
                    y = ly,
                    rotationDeg = local.rotationDeg,
                    scaleX = local.scaleX,
                    scaleY = local.scaleY
                )
            } else {
                val p = world.getValue(parentBone)
                val rad = p.rotationDeg * PI / 180.0
                val sx = lx * p.scaleX
                val sy = ly * p.scaleY
                val rx = sx * cos(rad) - sy * sin(rad)
                val ry = sx * sin(rad) + sy * cos(rad)
                world[bone] = WorldBoneTransform(
                    x = p.x + rx,
                    y = p.y + ry,
                    rotationDeg = p.rotationDeg + local.rotationDeg,
                    scaleX = p.scaleX * local.scaleX,
                    scaleY = p.scaleY * local.scaleY
                )
            }
        }
        return world
    }
}

class SpringBoneState(
    var angle1Deg: Double = 0.0,
    var velocity1Deg: Double = 0.0,
    var angle2Deg: Double = 0.0,
    var velocity2Deg: Double = 0.0,
    var squashOffset: Double = 0.0,
    var squashVelocity: Double = 0.0,
    var gazeX: Double = 0.0,
    var gazeY: Double = 0.0
) {
    fun triggerSquashImpulse(impulse: Double) {
        squashVelocity += impulse
    }

    fun triggerScarfImpulse(angularVelocityDeg: Double) {
        velocity1Deg += angularVelocityDeg
        velocity2Deg += angularVelocityDeg * 0.65
    }

    fun step(
        dt: Double,
        horizontalAccel: Double = 0.0,
        verticalAccel: Double = 0.0,
        windDeg: Double = 0.0,
        targetGaze: RigPoint = RigPoint.zero
    ) {
        if (dt <= 0.0 || !dt.isFinite()) return
        val clampedDT = min(0.1, dt)
        val steps = max(1, ceil(clampedDT / (1.0 / 120.0)).toInt())
        val h = clampedDT / steps.toDouble()

        val k1 = 92.0
        val c1 = 9.6
        val k2 = 68.0
        val c2 = 8.2
        val kSquash = 185.0
        val cSquash = 12.8
        val gazeSpeed = 9.2

        val gtx = targetGaze.x.coerceIn(-1.0, 1.0)
        val gty = targetGaze.y.coerceIn(-1.0, 1.0)

        repeat(steps) {
            val rest1 = windDeg - 18.0 * horizontalAccel
            val a1 = -k1 * (angle1Deg - rest1) - c1 * velocity1Deg
            velocity1Deg += a1 * h
            angle1Deg = (angle1Deg + velocity1Deg * h).coerceIn(-55.0, 55.0)

            val rest2 = 0.55 * windDeg - 0.14 * velocity1Deg - 12.0 * horizontalAccel
            val a2 = -k2 * (angle2Deg - rest2) - c2 * velocity2Deg
            velocity2Deg += a2 * h
            angle2Deg = (angle2Deg + velocity2Deg * h).coerceIn(-65.0, 65.0)

            val targetSquash = (-0.06 * verticalAccel).coerceIn(-0.16, 0.16)
            val aSquash = -kSquash * (squashOffset - targetSquash) - cSquash * squashVelocity
            squashVelocity += aSquash * h
            squashOffset = (squashOffset + squashVelocity * h).coerceIn(-0.24, 0.24)

            val alpha = min(1.0, gazeSpeed * h)
            gazeX += (gtx - gazeX) * alpha
            gazeY += (gty - gazeY) * alpha
        }
    }

    fun apply(pose: RigPose): RigPose {
        val nextBones = pose.bones.toMutableMap()
        var shadow = pose.clampedShadowScale
        var gaze = pose.gazeOffset

        val tail1 = nextBones[PenguinBoneID.SCARF_TAIL_1] ?: BoneTransform.identity
        nextBones[PenguinBoneID.SCARF_TAIL_1] = tail1.copy(rotationDeg = tail1.rotationDeg + angle1Deg)

        val tail2 = nextBones[PenguinBoneID.SCARF_TAIL_2] ?: BoneTransform.identity
        nextBones[PenguinBoneID.SCARF_TAIL_2] = tail2.copy(rotationDeg = tail2.rotationDeg + angle2Deg)

        if (abs(squashOffset) > 0.0001) {
            val sy = (1.0 + squashOffset).coerceIn(0.72, 1.28)
            val sx = 1.0 / sqrt(sy)
            val root = nextBones[PenguinBoneID.ROOT] ?: BoneTransform.identity
            nextBones[PenguinBoneID.ROOT] = root.copy(
                scaleX = root.scaleX * sx,
                scaleY = root.scaleY * sy
            )
            shadow = max(0.3, shadow * sx)
        }

        if (abs(gazeX) > 0.001 || abs(gazeY) > 0.001) {
            val head = nextBones[PenguinBoneID.HEAD] ?: BoneTransform.identity
            nextBones[PenguinBoneID.HEAD] = head.copy(
                dx = head.dx + gazeX * 0.018,
                dy = head.dy + gazeY * 0.014,
                rotationDeg = head.rotationDeg + gazeX * 7.5
            )
            val eyes = nextBones[PenguinBoneID.EYES] ?: BoneTransform.identity
            nextBones[PenguinBoneID.EYES] = eyes.copy(
                dx = eyes.dx + gazeX * 0.014,
                dy = eyes.dy + gazeY * 0.010
            )
            gaze = RigPoint(gazeX, gazeY)
        }

        return pose.copy(
            bones = nextBones,
            shadowScale = shadow,
            gazeOffset = gaze
        )
    }
}

enum class PenguinAnimState(val fallbackStickerKey: String) {
    IDLE("stk_penguin_idle"),
    WALKING("stk_penguin_backpack"),
    WAVING("stk_penguin_waving"),
    HAPPY_BOUNCE("stk_penguin_cheer"),
    EATING("stk_penguin_eating"),
    PETTED_BLISS("stk_penguin_petted"),
    SLEEPY_NOD("stk_penguin_sleepy"),
    HUNGRY_PLEAD("stk_penguin_hungry"),
    WRITING("stk_penguin_writing"),
    SHOPKEEPER("stk_penguin_waving"),
    ROYAL_POSE("stk_penguin_happy"),
    DRAGGED_DANGLE("stk_penguin_happy");

    companion object {
        fun fromPose(pose: PenguinPose): PenguinAnimState = when (pose) {
            PenguinPose.IDLE, PenguinPose.READING -> IDLE
            PenguinPose.HAPPY, PenguinPose.CHEER -> HAPPY_BOUNCE
            PenguinPose.EATING -> EATING
            PenguinPose.HUNGRY -> HUNGRY_PLEAD
            PenguinPose.PETTED -> PETTED_BLISS
            PenguinPose.SLEEPY -> SLEEPY_NOD
            PenguinPose.WAVING -> WAVING
            PenguinPose.WRITING -> WRITING
            PenguinPose.BACKPACK -> WALKING
        }

        fun fromMood(mood: PenguinMood): PenguinAnimState = when (mood) {
            PenguinMood.CALM, PenguinMood.HAPPY, PenguinMood.COZY -> IDLE
            PenguinMood.HUNGRY -> HUNGRY_PLEAD
            PenguinMood.SLEEPY -> SLEEPY_NOD
            PenguinMood.EXCITED -> HAPPY_BOUNCE
        }
    }
}

object SkeletonClipEvaluator {
    const val BLINK_DURATION_SECONDS = 0.14
    const val MIN_BLINK_INTERVAL_SECONDS = 2.8
    const val MAX_BLINK_INTERVAL_SECONDS = 5.5
    private const val DEFAULT_BLINK_SEED: ULong = 0x5049_5032uL

    fun blinkFactor(timeSeconds: Double, seed: ULong = DEFAULT_BLINK_SEED): Double {
        if (!timeSeconds.isFinite()) return 0.0
        val period = (MIN_BLINK_INTERVAL_SECONDS + MAX_BLINK_INTERVAL_SECONDS) * 0.5
        val halfJitter = (MAX_BLINK_INTERVAL_SECONDS - MIN_BLINK_INTERVAL_SECONDS) * 0.25
        val baseIndex = floor(timeSeconds / period).toLong()
        for (k in (baseIndex - 1L)..(baseIndex + 1L)) {
            val u = unitHash(seed, k)
            val blinkStart = k.toDouble() * period + (2.0 * u - 1.0) * halfJitter
            val elapsed = timeSeconds - blinkStart
            if (elapsed in 0.0..BLINK_DURATION_SECONDS) {
                return sin((elapsed / BLINK_DURATION_SECONDS) * PI).coerceIn(0.0, 1.0)
            }
        }
        return 0.0
    }

    fun blend(
        from: RigPose,
        to: RigPose,
        progress: Double,
        eased: Boolean = true
    ): RigPose {
        val c = progress.coerceIn(0.0, 1.0)
        val u = if (eased) c * c * (3.0 - 2.0 * c) else c
        val keys = from.bones.keys + to.bones.keys
        val blendedBones = LinkedHashMap<PenguinBoneID, BoneTransform>(keys.size)
        for (bone in keys) {
            blendedBones[bone] = from.transform(bone).blended(to.transform(bone), u)
        }
        return RigPose(
            bones = blendedBones,
            eyes = if (u < 0.5) from.eyes else to.eyes,
            beak = if (u < 0.5) from.beak else to.beak,
            blinkAmount = from.clampedBlinkAmount + (to.clampedBlinkAmount - from.clampedBlinkAmount) * u,
            blushIntensity = from.clampedBlushIntensity + (to.clampedBlushIntensity - from.clampedBlushIntensity) * u,
            shadowScale = from.clampedShadowScale + (to.clampedShadowScale - from.clampedShadowScale) * u,
            gazeOffset = RigPoint(
                x = from.gazeOffset.x + (to.gazeOffset.x - from.gazeOffset.x) * u,
                y = from.gazeOffset.y + (to.gazeOffset.y - from.gazeOffset.y) * u
            )
        )
    }

    fun staticPose(state: PenguinAnimState): RigPose {
        val sampleTime = when (state) {
            PenguinAnimState.WAVING -> 0.25
            PenguinAnimState.EATING -> 0.12
            PenguinAnimState.WRITING -> 0.30
            PenguinAnimState.SHOPKEEPER -> 0.20
            PenguinAnimState.ROYAL_POSE -> 0.20
            else -> 0.0
        }
        return evaluate(state, sampleTime, enableBlink = false)
    }

    fun evaluate(
        state: PenguinAnimState,
        timeSeconds: Double,
        enableBlink: Boolean = true,
        blinkSeed: ULong = DEFAULT_BLINK_SEED
    ): RigPose {
        val t = if (timeSeconds.isFinite()) timeSeconds else 0.0
        var pose = when (state) {
            PenguinAnimState.IDLE -> evaluateIdle(t)
            PenguinAnimState.WALKING -> evaluateWalking(t)
            PenguinAnimState.WAVING -> evaluateWaving(t)
            PenguinAnimState.HAPPY_BOUNCE -> evaluateHappyBounce(t)
            PenguinAnimState.EATING -> evaluateEating(t)
            PenguinAnimState.PETTED_BLISS -> evaluatePettedBliss(t)
            PenguinAnimState.SLEEPY_NOD -> evaluateSleepyNod(t)
            PenguinAnimState.HUNGRY_PLEAD -> evaluateHungryPlead(t)
            PenguinAnimState.WRITING -> evaluateWriting(t)
            PenguinAnimState.SHOPKEEPER -> evaluateShopkeeper(t)
            PenguinAnimState.ROYAL_POSE -> evaluateRoyalPose(t)
            PenguinAnimState.DRAGGED_DANGLE -> evaluateDraggedDangle(t)
        }
        if (enableBlink && pose.eyes.allowsAutonomousBlink) {
            val factor = blinkFactor(t, blinkSeed)
            val nextBlink = max(pose.clampedBlinkAmount, factor)
            val nextEyes = if (factor >= 0.55) EyeExpression.BLINK else pose.eyes
            pose = pose.copy(eyes = nextEyes, blinkAmount = nextBlink)
        }
        return pose
    }

    private fun evaluateIdle(t: Double): RigPose {
        val breath = sin(2.0 * PI * t / 3.4)
        val sway = sin(2.0 * PI * t / 5.2)
        val headLag = sin(2.0 * PI * (t - 0.52) / 5.2)
        val microRock = 0.35 * sin(2.0 * PI * t / 2.6)
        val norm = modPositive(t / 6.8, 1.0)
        val smileMoment = smoothPulse(norm, 0.44, 0.86, 0.07)
        val flutterMoment = smoothPulse(norm, 0.24, 0.38, 0.05)
        val patWave = sin(2.0 * PI * t / 0.48) * flutterMoment

        return RigPose(
            bones = mapOf(
                PenguinBoneID.ROOT to BoneTransform(
                    dy = -0.010 * smileMoment,
                    scaleX = 1.0 + 0.014 * smileMoment - 0.010 * breath,
                    scaleY = 1.0 - 0.010 * smileMoment + 0.018 * breath
                ),
                PenguinBoneID.PELVIS to BoneTransform(dx = 0.009 * sway, dy = -0.005 * breath),
                PenguinBoneID.TORSO to BoneTransform(
                    rotationDeg = 1.9 * sway + 0.7 * microRock,
                    scaleX = 1.0 - 0.011 * breath,
                    scaleY = 1.0 + 0.018 * breath
                ),
                PenguinBoneID.HEAD to BoneTransform(
                    dx = 0.004 * headLag,
                    dy = -0.005 * breath + 0.004 * smileMoment,
                    rotationDeg = 3.2 * headLag + 5.2 * smileMoment
                ),
                PenguinBoneID.LEFT_FLIPPER to BoneTransform(
                    rotationDeg = 44.0 + 4.2 * breath + 10.0 * patWave + 68.0 * smileMoment
                ),
                PenguinBoneID.RIGHT_FLIPPER to BoneTransform(
                    rotationDeg = -44.0 - 4.2 * breath - 10.0 * patWave - 68.0 * smileMoment
                ),
                PenguinBoneID.LEFT_FOOT to BoneTransform(rotationDeg = 13.0 + 2.2 * sway),
                PenguinBoneID.RIGHT_FOOT to BoneTransform(rotationDeg = -13.0 + 2.2 * sway),
                PenguinBoneID.SCARF_TAIL_1 to BoneTransform(rotationDeg = -4.2 * sway - 3.0 * smileMoment),
                PenguinBoneID.SCARF_TAIL_2 to BoneTransform(rotationDeg = -5.4 * headLag)
            ),
            eyes = if (smileMoment > 0.48) EyeExpression.HAPPY else EyeExpression.OPEN,
            beak = if (smileMoment > 0.56) BeakExpression.SMILE_OPEN else BeakExpression.CLOSED,
            blushIntensity = 0.96 + 0.06 * breath + 0.20 * smileMoment,
            shadowScale = 1.0 - 0.022 * breath
        )
    }

    private fun evaluateWalking(t: Double): RigPose {
        val phase = 2.0 * PI * t / 0.68
        val stride = sin(phase)
        val doubleBounce = abs(sin(phase))
        val leftLift = max(0.0, sin(phase))
        val rightLift = max(0.0, -sin(phase))

        return RigPose(
            bones = mapOf(
                PenguinBoneID.ROOT to BoneTransform(
                    dy = -0.026 * doubleBounce,
                    scaleX = 1.0 + 0.032 * (1.0 - doubleBounce),
                    scaleY = 1.0 - 0.026 * (1.0 - doubleBounce)
                ),
                PenguinBoneID.PELVIS to BoneTransform(dx = 0.026 * stride, rotationDeg = 3.2 * stride),
                PenguinBoneID.TORSO to BoneTransform(rotationDeg = 5.2 * stride, scaleY = 1.0 + 0.020 * doubleBounce),
                PenguinBoneID.HEAD to BoneTransform(dy = -0.009 * doubleBounce, rotationDeg = -3.8 * stride),
                PenguinBoneID.LEFT_FOOT to BoneTransform(
                    dx = -0.020 * cos(phase),
                    dy = -0.016 * leftLift,
                    rotationDeg = 15.0 * leftLift
                ),
                PenguinBoneID.RIGHT_FOOT to BoneTransform(
                    dx = 0.020 * cos(phase),
                    dy = -0.016 * rightLift,
                    rotationDeg = -15.0 * rightLift
                ),
                PenguinBoneID.LEFT_FLIPPER to BoneTransform(rotationDeg = 24.0 + 14.0 * stride),
                PenguinBoneID.RIGHT_FLIPPER to BoneTransform(rotationDeg = -24.0 + 14.0 * stride),
                PenguinBoneID.SCARF_TAIL_1 to BoneTransform(rotationDeg = -8.0 - 7.5 * stride),
                PenguinBoneID.SCARF_TAIL_2 to BoneTransform(rotationDeg = -6.0 - 9.5 * cos(phase))
            ),
            eyes = EyeExpression.HAPPY,
            beak = BeakExpression.CLOSED,
            blushIntensity = 0.98,
            shadowScale = 1.0 - 0.07 * doubleBounce
        )
    }

    private fun evaluateWaving(t: Double): RigPose {
        val sway = sin(2.0 * PI * t / 1.35)
        val wave = sin(2.0 * PI * t / 0.42)
        val hop = abs(sin(2.0 * PI * t / 1.35))

        return RigPose(
            bones = mapOf(
                PenguinBoneID.ROOT to BoneTransform(
                    dy = -0.020 * hop,
                    scaleX = 1.0 - 0.022 * hop,
                    scaleY = 1.0 + 0.030 * hop
                ),
                PenguinBoneID.TORSO to BoneTransform(rotationDeg = -3.2 + 3.0 * sway),
                PenguinBoneID.HEAD to BoneTransform(dy = -0.006 * hop, rotationDeg = 6.0 + 4.2 * sway),
                PenguinBoneID.LEFT_FLIPPER to BoneTransform(rotationDeg = 34.0 + 5.0 * sway),
                PenguinBoneID.RIGHT_FLIPPER to BoneTransform(rotationDeg = -124.0 + 18.0 * wave),
                PenguinBoneID.LEFT_FOOT to BoneTransform(rotationDeg = 13.0 + 2.0 * sway),
                PenguinBoneID.RIGHT_FOOT to BoneTransform(rotationDeg = -13.0 + 2.0 * sway),
                PenguinBoneID.SCARF_TAIL_1 to BoneTransform(rotationDeg = -7.0 * sway),
                PenguinBoneID.SCARF_TAIL_2 to BoneTransform(rotationDeg = -5.0 * wave)
            ),
            eyes = EyeExpression.HAPPY,
            beak = BeakExpression.SMILE_OPEN,
            blushIntensity = 1.08,
            shadowScale = 1.0 - 0.04 * hop
        )
    }

    private fun evaluateHappyBounce(t: Double): RigPose {
        val norm = modPositive(t / 0.94, 1.0)
        val jumpHeight: Double
        val scaleY: Double
        if (norm < 0.18) {
            val u = norm / 0.18
            jumpHeight = 0.0
            scaleY = 1.0 - 0.10 * sin(0.5 * PI * u)
        } else if (norm < 0.74) {
            val u = (norm - 0.18) / 0.56
            jumpHeight = sin(PI * u)
            scaleY = 1.0 + 0.085 * sin(PI * u)
        } else {
            val u = (norm - 0.74) / 0.26
            jumpHeight = 0.0
            scaleY = 1.0 - 0.085 * sin(PI * u)
        }
        val scaleX = 1.0 / sqrt(scaleY)
        val tilt = sin(2.0 * PI * norm)

        return RigPose(
            bones = mapOf(
                PenguinBoneID.ROOT to BoneTransform(dy = -0.088 * jumpHeight, scaleX = scaleX, scaleY = scaleY),
                PenguinBoneID.TORSO to BoneTransform(rotationDeg = 3.5 * tilt),
                PenguinBoneID.HEAD to BoneTransform(dy = -0.014 * jumpHeight, rotationDeg = -5.2 * tilt),
                PenguinBoneID.LEFT_FLIPPER to BoneTransform(rotationDeg = 82.0 + 38.0 * jumpHeight),
                PenguinBoneID.RIGHT_FLIPPER to BoneTransform(rotationDeg = -82.0 - 38.0 * jumpHeight),
                PenguinBoneID.LEFT_FOOT to BoneTransform(dy = 0.018 * jumpHeight, rotationDeg = 12.0 * jumpHeight),
                PenguinBoneID.RIGHT_FOOT to BoneTransform(dy = 0.018 * jumpHeight, rotationDeg = -12.0 * jumpHeight),
                PenguinBoneID.BLUSH to BoneTransform(scaleX = 1.16, scaleY = 1.16),
                PenguinBoneID.SCARF_TAIL_1 to BoneTransform(rotationDeg = -16.0 * jumpHeight),
                PenguinBoneID.SCARF_TAIL_2 to BoneTransform(rotationDeg = -12.0 * jumpHeight)
            ),
            eyes = EyeExpression.HAPPY,
            beak = BeakExpression.SMILE_OPEN,
            blushIntensity = 1.20,
            shadowScale = 1.0 - 0.20 * jumpHeight
        )
    }

    private fun evaluateEating(t: Double): RigPose {
        val chompPhase = sin(2.0 * PI * t / 0.42)
        val sway = sin(2.0 * PI * t / 1.25)
        val isOpen = chompPhase > 0.15
        val posChomp = max(0.0, chompPhase)

        return RigPose(
            bones = mapOf(
                PenguinBoneID.ROOT to BoneTransform(
                    dy = -0.008 * posChomp,
                    scaleX = 1.015 + 0.018 * chompPhase,
                    scaleY = 0.985 - 0.016 * chompPhase
                ),
                PenguinBoneID.TORSO to BoneTransform(rotationDeg = 3.4 * sway),
                PenguinBoneID.HEAD to BoneTransform(
                    dy = 0.012 + 0.010 * chompPhase,
                    rotationDeg = 5.0 * sway + 2.8 * chompPhase
                ),
                PenguinBoneID.BEAK to BoneTransform(
                    scaleX = 1.0 + 0.08 * posChomp,
                    scaleY = 1.0 + 0.20 * posChomp
                ),
                PenguinBoneID.LEFT_FLIPPER to BoneTransform(rotationDeg = -32.0 - 8.0 * chompPhase),
                PenguinBoneID.RIGHT_FLIPPER to BoneTransform(rotationDeg = 32.0 + 8.0 * chompPhase),
                PenguinBoneID.LEFT_FOOT to BoneTransform(rotationDeg = 13.0),
                PenguinBoneID.RIGHT_FOOT to BoneTransform(rotationDeg = -13.0)
            ),
            eyes = EyeExpression.HAPPY,
            beak = if (isOpen) BeakExpression.CHOMP else BeakExpression.CLOSED,
            blushIntensity = 1.18 + 0.10 * posChomp,
            shadowScale = 1.02
        )
    }

    private fun evaluatePettedBliss(t: Double): RigPose {
        val sway = sin(2.0 * PI * t / 1.65)
        val purr = sin(2.0 * PI * t / 0.22)

        return RigPose(
            bones = mapOf(
                PenguinBoneID.ROOT to BoneTransform(
                    scaleX = 1.065 + 0.007 * purr,
                    scaleY = 0.940 - 0.006 * purr
                ),
                PenguinBoneID.TORSO to BoneTransform(rotationDeg = 4.5 * sway),
                PenguinBoneID.HEAD to BoneTransform(
                    dy = 0.024,
                    rotationDeg = 8.5 * sway,
                    scaleX = 1.02,
                    scaleY = 0.97
                ),
                PenguinBoneID.BLUSH to BoneTransform(scaleX = 1.25, scaleY = 1.20),
                PenguinBoneID.LEFT_FLIPPER to BoneTransform(rotationDeg = -26.0 + 3.5 * purr),
                PenguinBoneID.RIGHT_FLIPPER to BoneTransform(rotationDeg = 26.0 - 3.5 * purr),
                PenguinBoneID.LEFT_FOOT to BoneTransform(rotationDeg = 14.0),
                PenguinBoneID.RIGHT_FOOT to BoneTransform(rotationDeg = -14.0)
            ),
            eyes = EyeExpression.BLISS,
            beak = BeakExpression.CLOSED,
            blushIntensity = 1.35,
            shadowScale = 1.06
        )
    }

    private fun evaluateSleepyNod(t: Double): RigPose {
        val breath = sin(2.0 * PI * t / 4.2)
        val norm = modPositive(t / 4.2, 1.0)
        val droop = if (norm < 0.76) {
            val u = norm / 0.76
            u * u
        } else {
            val u = (norm - 0.76) / 0.24
            max(0.0, 1.0 - sin(0.5 * PI * u))
        }

        return RigPose(
            bones = mapOf(
                PenguinBoneID.TORSO to BoneTransform(
                    rotationDeg = 3.0 * droop,
                    scaleX = 1.015 - 0.016 * breath,
                    scaleY = 0.985 + 0.026 * breath
                ),
                PenguinBoneID.HEAD to BoneTransform(
                    dy = 0.014 + 0.032 * droop,
                    rotationDeg = 9.5 * droop
                ),
                PenguinBoneID.LEFT_FLIPPER to BoneTransform(rotationDeg = -26.0 + 2.5 * breath),
                PenguinBoneID.RIGHT_FLIPPER to BoneTransform(rotationDeg = 26.0 - 2.5 * breath),
                PenguinBoneID.LEFT_FOOT to BoneTransform(rotationDeg = 12.0),
                PenguinBoneID.RIGHT_FOOT to BoneTransform(rotationDeg = -12.0)
            ),
            eyes = EyeExpression.SLEEPY,
            beak = if (breath > 0.78) BeakExpression.O_MOUTH else BeakExpression.CLOSED,
            blushIntensity = 0.78,
            shadowScale = 1.03
        )
    }

    private fun evaluateHungryPlead(t: Double): RigPose {
        val sway = sin(2.0 * PI * t / 1.7)
        val pat = sin(2.0 * PI * t / 0.76)

        return RigPose(
            bones = mapOf(
                PenguinBoneID.TORSO to BoneTransform(
                    dy = 0.008,
                    rotationDeg = 4.2 * sway,
                    scaleX = 1.02,
                    scaleY = 0.98
                ),
                PenguinBoneID.HEAD to BoneTransform(dy = -0.006, rotationDeg = -8.0 * sway),
                PenguinBoneID.LEFT_FLIPPER to BoneTransform(rotationDeg = -32.0 + 8.0 * pat),
                PenguinBoneID.RIGHT_FLIPPER to BoneTransform(rotationDeg = 32.0 - 8.0 * pat),
                PenguinBoneID.LEFT_FOOT to BoneTransform(rotationDeg = 12.0),
                PenguinBoneID.RIGHT_FOOT to BoneTransform(rotationDeg = -12.0)
            ),
            eyes = EyeExpression.PLEADING,
            beak = if (sway > 0.25) BeakExpression.O_MOUTH else BeakExpression.CLOSED,
            blushIntensity = 0.84,
            shadowScale = 1.01
        )
    }

    private fun evaluateWriting(t: Double): RigPose {
        val breath = sin(2.0 * PI * t / 3.4)
        val burstWindow = sin(2.0 * PI * t / 2.8)
        val isThinking = burstWindow < -0.35
        val scribbleAmp = if (isThinking) 0.12 else 1.0
        val scribble = sin(2.0 * PI * t / 0.30) * scribbleAmp
        val footSwing = sin(2.0 * PI * t / 1.9)

        return RigPose(
            bones = mapOf(
                PenguinBoneID.TORSO to BoneTransform(
                    rotationDeg = -1.8 + 1.2 * breath,
                    scaleX = 1.0 - 0.010 * breath,
                    scaleY = 1.0 + 0.016 * breath
                ),
                PenguinBoneID.HEAD to BoneTransform(
                    dy = 0.012,
                    rotationDeg = (if (isThinking) 5.5 else -4.8) + 1.8 * scribble
                ),
                PenguinBoneID.LEFT_FLIPPER to BoneTransform(rotationDeg = -34.0 + 2.2 * breath),
                PenguinBoneID.RIGHT_FLIPPER to BoneTransform(rotationDeg = 36.0 + 12.0 * scribble),
                PenguinBoneID.HAND_SOCKET to BoneTransform(
                    dx = -0.14 + 0.014 * scribble,
                    dy = 0.04 + 0.008 * abs(scribble),
                    rotationDeg = -12.0 + 8.0 * scribble
                ),
                PenguinBoneID.LEFT_FOOT to BoneTransform(rotationDeg = 6.0 + 6.0 * footSwing),
                PenguinBoneID.RIGHT_FOOT to BoneTransform(rotationDeg = -6.0 - 6.0 * footSwing)
            ),
            eyes = if (isThinking) EyeExpression.HAPPY else EyeExpression.FOCUSED,
            beak = BeakExpression.CLOSED,
            blushIntensity = 0.96,
            shadowScale = 0.96
        )
    }

    private fun evaluateShopkeeper(t: Double): RigPose {
        val sway = sin(2.0 * PI * t / 1.9)
        val bounce = abs(sin(2.0 * PI * t / 1.9))
        val wave = sin(2.0 * PI * t / 0.68)

        return RigPose(
            bones = mapOf(
                PenguinBoneID.ROOT to BoneTransform(
                    dy = -0.020 * bounce,
                    scaleX = 1.0 - 0.015 * bounce,
                    scaleY = 1.0 + 0.024 * bounce
                ),
                PenguinBoneID.TORSO to BoneTransform(rotationDeg = 3.4 * sway),
                PenguinBoneID.HEAD to BoneTransform(dy = -0.005 * bounce, rotationDeg = -5.2 * sway),
                PenguinBoneID.LEFT_FLIPPER to BoneTransform(rotationDeg = 114.0 + 14.0 * wave),
                PenguinBoneID.RIGHT_FLIPPER to BoneTransform(rotationDeg = -114.0 + 14.0 * wave),
                PenguinBoneID.LEFT_FOOT to BoneTransform(rotationDeg = 13.0),
                PenguinBoneID.RIGHT_FOOT to BoneTransform(rotationDeg = -13.0)
            ),
            eyes = EyeExpression.HAPPY,
            beak = BeakExpression.SMILE_OPEN,
            blushIntensity = 1.12,
            shadowScale = 1.0 - 0.04 * bounce
        )
    }

    private fun evaluateRoyalPose(t: Double): RigPose {
        val breath = sin(2.0 * PI * t / 3.5)
        val wave = sin(2.0 * PI * t / 0.88)
        val poise = sin(2.0 * PI * t / 4.8)

        return RigPose(
            bones = mapOf(
                PenguinBoneID.TORSO to BoneTransform(
                    rotationDeg = 2.4 * poise,
                    scaleX = 1.0 - 0.010 * breath,
                    scaleY = 1.015 + 0.018 * breath
                ),
                PenguinBoneID.HEAD to BoneTransform(dy = -0.006, rotationDeg = 4.2 * poise),
                PenguinBoneID.LEFT_FLIPPER to BoneTransform(rotationDeg = 22.0 + 4.0 * breath),
                PenguinBoneID.RIGHT_FLIPPER to BoneTransform(rotationDeg = -118.0 + 16.0 * wave),
                PenguinBoneID.HEAD_SOCKET to BoneTransform(dy = -0.004 * breath, rotationDeg = -1.2 * poise),
                PenguinBoneID.SCARF_TAIL_1 to BoneTransform(rotationDeg = -4.0 - 4.5 * poise),
                PenguinBoneID.SCARF_TAIL_2 to BoneTransform(rotationDeg = -3.0 - 3.5 * wave),
                PenguinBoneID.LEFT_FOOT to BoneTransform(rotationDeg = 13.0),
                PenguinBoneID.RIGHT_FOOT to BoneTransform(rotationDeg = -13.0)
            ),
            eyes = EyeExpression.HAPPY,
            beak = BeakExpression.SMILE_OPEN,
            blushIntensity = 1.08,
            shadowScale = 0.98
        )
    }

    private fun evaluateDraggedDangle(t: Double): RigPose {
        val kick = sin(2.0 * PI * t / 0.24)
        val sway = sin(2.0 * PI * t / 0.85)

        return RigPose(
            bones = mapOf(
                PenguinBoneID.ROOT to BoneTransform(scaleX = 0.95, scaleY = 1.06),
                PenguinBoneID.PELVIS to BoneTransform(rotationDeg = 7.5 * sway),
                PenguinBoneID.TORSO to BoneTransform(rotationDeg = 4.5 * sway),
                PenguinBoneID.HEAD to BoneTransform(rotationDeg = -7.0 * sway),
                PenguinBoneID.LEFT_FLIPPER to BoneTransform(rotationDeg = 95.0 + 18.0 * kick),
                PenguinBoneID.RIGHT_FLIPPER to BoneTransform(rotationDeg = -95.0 + 18.0 * kick),
                PenguinBoneID.LEFT_FOOT to BoneTransform(dy = 0.02 + 0.026 * kick, rotationDeg = 14.0 + 28.0 * kick),
                PenguinBoneID.RIGHT_FOOT to BoneTransform(dy = 0.02 - 0.026 * kick, rotationDeg = -14.0 + 28.0 * kick),
                PenguinBoneID.SCARF_TAIL_1 to BoneTransform(rotationDeg = -15.0 * sway),
                PenguinBoneID.SCARF_TAIL_2 to BoneTransform(rotationDeg = -17.0 * sway)
            ),
            eyes = EyeExpression.OPEN,
            beak = BeakExpression.O_MOUTH,
            blushIntensity = 1.08,
            shadowScale = 0.55
        )
    }

    private fun modPositive(x: Double, m: Double): Double {
        val r = x % m
        return if (r < 0.0) r + m else r
    }

    private fun smoothPulse(x: Double, start: Double, end: Double, feather: Double): Double {
        if (x <= start || x >= end) return 0.0
        val f = max(0.001, feather)
        val uIn = ((x - start) / f).coerceIn(0.0, 1.0)
        val uOut = ((end - x) / f).coerceIn(0.0, 1.0)
        val u = min(uIn, uOut)
        return u * u * (3.0 - 2.0 * u)
    }

    private fun unitHash(seed: ULong, index: Long): Double {
        val mixedIndex = index.toULong() * 0x9E37_79B9_7F4A_7C15uL
        var z = seed xor mixedIndex
        z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
        z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
        z = z xor (z shr 31)
        val mantissa = z and 0x1F_FFFF_FFFF_FFFFuL
        return mantissa.toDouble() / 0x1F_FFFF_FFFF_FFFFuL.toDouble()
    }
}
