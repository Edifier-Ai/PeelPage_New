package com.peelpage.penguinjournal.feature.calendar

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.SystemClock
import android.view.Surface
import android.view.WindowManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import com.peelpage.penguinjournal.core.designsystem.feedback.PeelHaptics
import org.jbox2d.callbacks.ContactImpulse
import org.jbox2d.callbacks.ContactListener
import org.jbox2d.collision.Manifold
import org.jbox2d.collision.shapes.ChainShape
import org.jbox2d.collision.shapes.CircleShape
import org.jbox2d.collision.shapes.PolygonShape
import org.jbox2d.common.Vec2
import org.jbox2d.dynamics.Body
import org.jbox2d.dynamics.BodyDef
import org.jbox2d.dynamics.BodyType
import org.jbox2d.dynamics.FixtureDef
import org.jbox2d.dynamics.World
import org.jbox2d.dynamics.contacts.Contact
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.random.Random

internal data class JarPiece(
    val id: String,
    val stickerId: String,
    val x: Double,
    val y: Double,
    val rotation: Double
)

internal data class JarRenderNode(
    val id: String,
    val stickerId: String,
    val centerSceneDp: Offset,
    val widthDp: Float,
    val heightDp: Float,
    val rotationRadians: Float,
    val shadowOffsetSceneDp: Offset
)

private data class ScheduledShakePulse(
    val triggerElapsedMs: Long,
    val vxDp: Float,
    val vyDp: Float,
    val spinRad: Float,
    val hapticIntensity: Float
)

private class StickerBodySlot(
    val id: String,
    var stickerId: String,
    var body: Body,
    var widthDp: Float,
    var heightDp: Float
)

internal class JarPhysicsController(
    private val context: Context
) : ContactListener, SensorEventListener {

    var reduceMotion: Boolean = false
    var quietMode: Boolean = false
    var onTapRecord: ((String) -> Unit)? = null
    var onAutoSettle: ((List<JarPiece>) -> Unit)? = null

    var frameTick by mutableLongStateOf(0L)
        private set

    var isIdleSleeping by mutableStateOf(false)
        private set

    private val appContext = context.applicationContext
    private val sensorManager = appContext.getSystemService(Context.SENSOR_SERVICE) as? SensorManager

    private var world: World = createFreshWorld()
    private var wallBody: Body? = null
    private val slotsById = LinkedHashMap<String, StickerBodySlot>()
    private var pendingItems: List<JarPiece> = emptyList()
    private var hasPerformedInitialSpawn = false

    private var widthDp: Float = 0f
    private var heightDp: Float = 0f
    private var builtWallWidthDp: Float = 0f
    private var builtWallHeightDp: Float = 0f

    private var wantsSimulationActive = false
    private var activeSensorsRegistered = false
    private var lowPowerSensorRegistered = false

    private var sceneStartElapsedMs = SystemClock.elapsedRealtime()
    private var lastHapticElapsedMs = 0L
    private var lastSensorShakeBurstMs = 0L
    private var settledDurationSec = 0f
    private var hasSavedCurrentRest = false

    private var gravityUnitX = 0f
    private var gravityUnitY = -1f
    private var gravityZ = 0f
    private var smoothedShakeX = 0f
    private var smoothedShakeY = 0f
    private var latestUserAccelZ = 0f
    private var currentRotationRateZ = 0f
    private var previousRotationRateZ = 0f
    private var smoothedAngularAccelZ = 0f

    private var hasDedicatedGravity = false
    private var hasDedicatedLinearAccel = false
    private var fallbackLpX = 0f
    private var fallbackLpY = 9.80665f
    private var fallbackLpZ = 0f
    private var fallbackInitialized = false

    private var sleepBaseX = 0f
    private var sleepBaseY = 0f
    private var sleepBaseZ = 0f
    private var hasSleepBaseline = false

    private var grabbedSlotId: String? = null
    private var touchStartDp = Offset.Zero
    private var touchLastDp = Offset.Zero
    private var touchLastTimeMs = 0L
    private var touchVelXDp = 0f
    private var touchVelYDp = 0f
    private var touchDidDrag = false

    private val scheduledPulses = ArrayList<ScheduledShakePulse>(4)
    private var cachedRenderList: List<JarRenderNode> = emptyList()

    private val nominalStickerSideDp: Float
        get() = (widthDp * 0.180f).coerceIn(38f, 56f)

    private val safetyMarginDp: Float
        get() = nominalStickerSideDp * 0.43f

    private val hasValidBounds: Boolean
        get() = widthDp > 90f && heightDp > 120f

    fun renderNodes(): List<JarRenderNode> = cachedRenderList

    fun updateViewportSize(newWidthDp: Float, newHeightDp: Float) {
        if (newWidthDp <= 90f || newHeightDp <= 120f) return
        val delta = hypot(newWidthDp - widthDp, newHeightDp - heightDp)
        if (delta < 1.0f && wallBody != null) return

        val oldWidth = widthDp
        val oldHeight = heightDp
        widthDp = newWidthDp
        heightDp = newHeightDp
        rebuildWalls()

        if (!hasPerformedInitialSpawn && pendingItems.isNotEmpty()) {
            reconcileNodes(pendingItems, forceFullRebuild = true)
        } else if (slotsById.isNotEmpty()) {
            if (hypot(newWidthDp - oldWidth, newHeightDp - oldHeight) > 18f) {
                rebuildAllFixturesForCurrentSize()
            }
            clampAllBodiesInsideCavity()
            wakeAllBodies()
        }
        refreshRenderSnapshot()
    }

    fun setSimulationActive(active: Boolean) {
        val changed = wantsSimulationActive != active
        wantsSimulationActive = active
        if (changed && active) {
            isIdleSleeping = false
        }
        refreshSensorExecutionState()
    }

    fun syncItems(rawItems: List<JarPiece>) {
        val items = if (rawItems.size > MAX_PHYSICS_STICKERS) {
            rawItems.takeLast(MAX_PHYSICS_STICKERS)
        } else {
            rawItems
        }
        pendingItems = items
        if (!hasValidBounds) return
        reconcileNodes(items, forceFullRebuild = !hasPerformedInitialSpawn)
        refreshRenderSnapshot()
    }

    fun applySimulatedShakeBurst() {
        if (!hasValidBounds || slotsById.isEmpty()) return
        wakeFromIdleSleep()
        wakeAllBodies()

        val now = SystemClock.elapsedRealtime()
        scheduledPulses.clear()
        scheduledPulses += ScheduledShakePulse(now, -860f, 1420f, 10.5f, 0.80f)
        scheduledPulses += ScheduledShakePulse(now + 100L, 940f, 1360f, -11.5f, 0.55f)
        scheduledPulses += ScheduledShakePulse(now + 200L, -580f, 980f, 8.5f, 0.55f)
        drainDueShakePulses(now)
        frameTick += 1L
    }

    fun stepFrame(dtSeconds: Float) {
        if (!hasValidBounds || !wantsSimulationActive || isIdleSleeping) return
        if (wallBody == null) rebuildWalls()

        val dt = dtSeconds.coerceIn(1f / 240f, 1f / 20f)
        drainDueShakePulses(SystemClock.elapsedRealtime())

        smoothedShakeX *= 0.88f
        smoothedShakeY *= 0.88f
        latestUserAccelZ *= 0.82f
        world.setGravity(
            Vec2(
                gravityUnitX * BASE_GRAVITY_MAG + smoothedShakeX,
                gravityUnitY * BASE_GRAVITY_MAG + smoothedShakeY
            )
        )

        val rawAlphaZ = (currentRotationRateZ - previousRotationRateZ) / dt
        previousRotationRateZ = currentRotationRateZ
        val clampedAlphaZ = rawAlphaZ.coerceIn(-55f, 55f)
        smoothedAngularAccelZ = smoothedAngularAccelZ * 0.55f + clampedAlphaZ * 0.45f

        applyPreStepForces(dt)
        world.step(dt, VELOCITY_ITERATIONS, POSITION_ITERATIONS)
        val allQuiet = postStepClampAndMeasureQuiet()
        refreshRenderSnapshot()
        updateSettleAndSleep(dt, allQuiet)
    }

    fun onPointerDown(sceneDp: Offset, timeMs: Long) {
        if (!hasValidBounds) return
        wakeFromIdleSleep()
        wakeAllBodies()
        touchStartDp = sceneDp
        touchLastDp = sceneDp
        touchLastTimeMs = timeMs
        touchVelXDp = 0f
        touchVelYDp = 0f
        touchDidDrag = false
        grabbedSlotId = hitTestTopSticker(sceneDp)
    }

    fun onPointerMove(sceneDp: Offset, timeMs: Long) {
        if (!hasValidBounds) return
        val dtSec = max(1f / 240f, (timeMs - touchLastTimeMs) / 1000f)
        val instVx = (sceneDp.x - touchLastDp.x) / dtSec
        val instVy = (sceneDp.y - touchLastDp.y) / dtSec
        touchVelXDp = touchVelXDp * 0.35f + instVx * 0.65f
        touchVelYDp = touchVelYDp * 0.35f + instVy * 0.65f
        touchLastDp = sceneDp
        touchLastTimeMs = timeMs

        val movedDist = hypot(sceneDp.x - touchStartDp.x, sceneDp.y - touchStartDp.y)
        if (!touchDidDrag && movedDist > 9f) {
            touchDidDrag = true
            if (!quietMode) PeelHaptics.selection(context)
        }
        if (!touchDidDrag) return

        wakeAllBodies()
        if (grabbedSlotId == null) {
            stirBodiesNearFinger(sceneDp)
        }
    }

    fun onPointerUp(sceneDp: Offset) {
        if (!hasValidBounds) {
            clearTouchTracking()
            return
        }
        if (!touchDidDrag) {
            val tappedId = grabbedSlotId ?: hitTestTopSticker(sceneDp)
            if (tappedId != null) {
                hopTappedBody(tappedId)
                onTapRecord?.invoke(tappedId)
            } else {
                applyGlassTapRipple(sceneDp)
            }
        } else {
            val grabbed = grabbedSlotId?.let { slotsById[it] }
            if (grabbed != null) {
                grabbed.body.isAwake = true
                val throwVx = (touchVelXDp * 0.85f).coerceIn(-1650f, 1650f)
                val throwVy = (touchVelYDp * 0.85f).coerceIn(-1650f, 1650f)
                grabbed.body.linearVelocity = Vec2(dpToM(throwVx), dpToM(throwVy))
                val spinDelta = (-touchVelXDp * 0.008f).coerceIn(-12f, 12f)
                grabbed.body.angularVelocity = (grabbed.body.angularVelocity + spinDelta)
                    .coerceIn(-MAX_ANGULAR_SPEED, MAX_ANGULAR_SPEED)
            }
        }
        clearTouchTracking()
    }

    fun onPointerCancel() {
        clearTouchTracking()
    }

    fun settledPieces(): List<JarPiece> {
        if (!hasValidBounds) return emptyList()
        val out = ArrayList<JarPiece>(slotsById.size)
        for (slot in slotsById.values) {
            val pos = slot.body.position
            val scenePt = Offset(mToDp(pos.x), mToDp(pos.y))
            val (nx, ny) = JarCavityGeometry.normalizedFromScenePoint(scenePt, widthDp, heightDp)
            if (nx.isFinite() && ny.isFinite()) {
                out += JarPiece(
                    id = slot.id,
                    stickerId = slot.stickerId,
                    x = nx,
                    y = ny,
                    rotation = slot.body.angle.toDouble()
                )
            }
        }
        return out
    }

    fun dispose() {
        wantsSimulationActive = false
        unregisterActiveSensors()
        unregisterLowPowerSensor()
        scheduledPulses.clear()
    }

    private fun createFreshWorld(): World =
        World(Vec2(0f, -BASE_GRAVITY_MAG)).also { it.setContactListener(this) }

    private fun rebuildWalls() {
        if (!hasValidBounds) return
        if (abs(builtWallWidthDp - widthDp) < 0.5f &&
            abs(builtWallHeightDp - heightDp) < 0.5f &&
            wallBody != null
        ) {
            return
        }
        wallBody?.let { world.destroyBody(it) }
        val wallVerts = Array(JarCavityGeometry.physicsWallUVTop.size) { idx ->
            val pt = JarCavityGeometry.physicsWallUVTop[idx]
            Vec2(dpToM(pt.x * widthDp), dpToM((1f - pt.y) * heightDp))
        }
        val chain = ChainShape()
        chain.createLoop(wallVerts, wallVerts.size)

        val def = BodyDef().apply {
            type = BodyType.STATIC
            userData = WALL_USER_DATA
        }
        val created = world.createBody(def)
        val fixture = FixtureDef().apply {
            shape = chain
            density = 0f
            friction = 0.30f
            restitution = 0.28f
        }
        created.createFixture(fixture)
        wallBody = created
        builtWallWidthDp = widthDp
        builtWallHeightDp = heightDp
    }

    private fun reconcileNodes(items: List<JarPiece>, forceFullRebuild: Boolean) {
        if (forceFullRebuild) {
            world = createFreshWorld()
            wallBody = null
            builtWallWidthDp = 0f
            builtWallHeightDp = 0f
            slotsById.clear()
            rebuildWalls()

            items.forEachIndexed { index, item ->
                slotsById[item.id] = createStickerSlot(item, index, isLiveTopDrop = false)
            }
            hasPerformedInitialSpawn = true
            sceneStartElapsedMs = SystemClock.elapsedRealtime()
            wakeFromIdleSleep()
            wakeAllBodies()
            return
        }

        val incomingIds = items.map { it.id }.toHashSet()
        var mutated = false

        val toRemove = slotsById.keys.filter { !incomingIds.contains(it) }
        for (id in toRemove) {
            slotsById.remove(id)?.let { world.destroyBody(it.body) }
            mutated = true
        }

        val reordered = LinkedHashMap<String, StickerBodySlot>(items.size)
        items.forEachIndexed { index, item ->
            val existing = slotsById[item.id]
            if (existing != null) {
                if (existing.stickerId != item.stickerId) {
                    val savedPos = Vec2(existing.body.position.x, existing.body.position.y)
                    val savedAngle = existing.body.angle
                    val savedVel = Vec2(existing.body.linearVelocity.x, existing.body.linearVelocity.y)
                    val savedAngVel = existing.body.angularVelocity
                    world.destroyBody(existing.body)
                    val replacement = createStickerSlot(item, index, isLiveTopDrop = false)
                    replacement.body.setTransform(savedPos, savedAngle)
                    replacement.body.linearVelocity = savedVel
                    replacement.body.angularVelocity = savedAngVel
                    reordered[item.id] = replacement
                    mutated = true
                } else {
                    reordered[item.id] = existing
                }
            } else {
                reordered[item.id] = createStickerSlot(item, index, isLiveTopDrop = true)
                mutated = true
            }
        }

        slotsById.clear()
        slotsById.putAll(reordered)
        if (mutated) {
            wakeFromIdleSleep()
            wakeAllBodies()
        }
    }

    private fun rebuildAllFixturesForCurrentSize() {
        val snapshot = slotsById.values.toList()
        slotsById.clear()
        snapshot.forEachIndexed { index, oldSlot ->
            val pos = Vec2(oldSlot.body.position.x, oldSlot.body.position.y)
            val angle = oldSlot.body.angle
            val vel = Vec2(oldSlot.body.linearVelocity.x, oldSlot.body.linearVelocity.y)
            val angVel = oldSlot.body.angularVelocity
            world.destroyBody(oldSlot.body)
            val piece = JarPiece(oldSlot.id, oldSlot.stickerId, 0.5, 0.5, angle.toDouble())
            val rebuilt = createStickerSlot(piece, index, isLiveTopDrop = false)
            rebuilt.body.setTransform(pos, angle)
            rebuilt.body.linearVelocity = vel
            rebuilt.body.angularVelocity = angVel
            slotsById[oldSlot.id] = rebuilt
        }
    }

    private fun createStickerSlot(item: JarPiece, index: Int, isLiveTopDrop: Boolean): StickerBodySlot {
        val baseSide = nominalStickerSideDp
        val hullEntry = StickerHullCache.entry(appContext, item.stickerId)
        val sqrtAspect = sqrt(hullEntry.aspect)
        val targetWidthDp = baseSide * sqrtAspect
        val targetHeightDp = baseSide / sqrtAspect
        val margin = max(targetWidthDp, targetHeightDp) * 0.44f

        val spawnSceneDp: Offset
        val initialAngle: Float
        if (isLiveTopDrop) {
            val nx = item.x.takeIf { it.isFinite() } ?: (0.35 + (index % 3) * 0.15)
            val ny = max(0.82, item.y.takeIf { it.isFinite() } ?: 0.86)
            spawnSceneDp = JarCavityGeometry.scenePointFromNormalized(nx, ny, widthDp, heightDp, margin)
            initialAngle = (Random.nextFloat() * 0.44f) - 0.22f
        } else {
            spawnSceneDp = JarCavityGeometry.scenePointFromNormalized(item.x, item.y, widthDp, heightDp, margin)
            initialAngle = item.rotation.toFloat()
        }

        val bodyDef = BodyDef().apply {
            type = BodyType.DYNAMIC
            position.set(dpToM(spawnSceneDp.x), dpToM(spawnSceneDp.y))
            angle = initialAngle
            bullet = true
            fixedRotation = false
            linearDamping = 0.13f
            angularDamping = 0.16f
            userData = item.id
        }
        val body = world.createBody(bodyDef)
        attachStickerFixture(body, item.id, hullEntry, targetWidthDp, targetHeightDp)

        if (isLiveTopDrop) {
            val vx = (Random.nextFloat() * 90f) - 45f
            body.linearVelocity = Vec2(dpToM(vx), dpToM(-110f))
            body.angularVelocity = (Random.nextFloat() * 4.4f) - 2.2f
        }
        return StickerBodySlot(
            id = item.id,
            stickerId = item.stickerId,
            body = body,
            widthDp = targetWidthDp,
            heightDp = targetHeightDp
        )
    }

    private fun attachStickerFixture(
        body: Body,
        recordId: String,
        hullEntry: StickerHullEntry,
        targetWidthDp: Float,
        targetHeightDp: Float
    ) {
        val comShiftYM = dpToM(targetHeightDp * 0.045f)
        val widthM = dpToM(targetWidthDp)
        val heightM = dpToM(targetHeightDp)
        val unitJitter = computeFnvUnitJitter(recordId)

        val polyVerts = buildValidatedBox2dHull(hullEntry.normalizedVertices, widthM, heightM, comShiftYM)
        val createdPoly = if (polyVerts != null) {
            runCatching {
                val poly = PolygonShape()
                poly.set(polyVerts, polyVerts.size)
                val fix = FixtureDef().apply {
                    shape = poly
                    density = 0.94f + unitJitter * 0.14f
                    restitution = 0.25f + unitJitter * 0.09f
                    friction = 0.34f + unitJitter * 0.09f
                }
                body.createFixture(fix)
            }.getOrNull()
        } else {
            null
        }

        if (createdPoly == null) {
            val circle = CircleShape().apply {
                m_radius = min(widthM, heightM) * 0.45f
                m_p.set(0f, comShiftYM)
            }
            val fix = FixtureDef().apply {
                shape = circle
                density = 0.94f + unitJitter * 0.14f
                restitution = 0.25f + unitJitter * 0.09f
                friction = 0.34f + unitJitter * 0.09f
            }
            body.createFixture(fix)
        }
    }

    private fun buildValidatedBox2dHull(
        normVerts: List<NormalizedPoint>,
        widthM: Float,
        heightM: Float,
        comShiftYM: Float
    ): Array<Vec2>? {
        if (normVerts.size !in 4..8) return null
        val filtered = ArrayList<Vec2>(normVerts.size)
        for (pt in normVerts) {
            val cand = Vec2(pt.x * widthM, pt.y * heightM + comShiftYM)
            val prev = filtered.lastOrNull()
            if (prev == null || hypot(cand.x - prev.x, cand.y - prev.y) > 0.008f) {
                filtered += cand
            }
        }
        if (filtered.size >= 2) {
            val first = filtered.first()
            val last = filtered.last()
            if (hypot(first.x - last.x, first.y - last.y) <= 0.008f) {
                filtered.removeAt(filtered.lastIndex)
            }
        }
        if (filtered.size !in 4..8) return null
        for (i in filtered.indices) {
            val a = filtered[i]
            val b = filtered[(i + 1) % filtered.size]
            val c = filtered[(i + 2) % filtered.size]
            val cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
            if (cross <= 1e-6f) return null
        }
        return filtered.toTypedArray()
    }

    private fun computeFnvUnitJitter(id: String): Float {
        var acc = 1469598103934665603uL
        for (b in id.encodeToByteArray()) {
            acc = acc xor (b.toInt() and 0xFF).toULong()
            acc *= 1099511628211uL
        }
        return (acc % 1000uL).toFloat() / 1000f
    }

    private fun applyPreStepForces(dt: Float) {
        val flatFactor = gravityZ * gravityZ
        val targetLinearDamping = 0.13f + flatFactor * 1.55f
        val targetAngularDamping = 0.16f + flatFactor * 1.15f
        val inPlaneMag = hypot(gravityUnitX, gravityUnitY)

        val cavityCenterXDp = JarCavityGeometry.CENTER_U * widthDp
        val cavityCenterYDp = heightDp * 0.42f
        val shakeSpeedMag = hypot(smoothedShakeX, smoothedShakeY)
        val zRattleMag = abs(latestUserAccelZ)
        val omegaZ = currentRotationRateZ
        val alphaZ = smoothedAngularAccelZ
        val nowSec = SystemClock.elapsedRealtime() / 1000f

        val grabbed = if (touchDidDrag) grabbedSlotId?.let { slotsById[it] } else null
        if (grabbed != null) {
            val clampedTarget = JarCavityGeometry.clampScenePoint(
                touchLastDp,
                widthDp,
                heightDp,
                safetyMarginDp * 0.88f
            )
            val curXDp = mToDp(grabbed.body.position.x)
            val curYDp = mToDp(grabbed.body.position.y)
            val vxDp = ((clampedTarget.x - curXDp) * 20f).coerceIn(-1550f, 1550f)
            val vyDp = ((clampedTarget.y - curYDp) * 20f).coerceIn(-1550f, 1550f)
            grabbed.body.isAwake = true
            grabbed.body.linearVelocity = Vec2(dpToM(vxDp), dpToM(vyDp))
        }

        var index = 0
        for (slot in slotsById.values) {
            val body = slot.body
            body.linearDamping = targetLinearDamping
            body.angularDamping = targetAngularDamping

            if (abs(omegaZ) > 0.18f || abs(alphaZ) > 1.2f) {
                applySwirlToBody(body, cavityCenterXDp, cavityCenterYDp, omegaZ, alphaZ, dt)
            }
            if ((shakeSpeedMag > 16f || zRattleMag > 0.35f) && slot.id != grabbed?.id) {
                applyScatterToBody(body, index, nowSec, shakeSpeedMag, zRattleMag, dt)
            }
            if (slot.id != grabbed?.id && inPlaneMag > 0.22f && shakeSpeedMag < 24f) {
                applyRightingTorque(body, index, inPlaneMag, targetAngularDamping, dt)
            }
            index += 1
        }
    }

    private fun applySwirlToBody(
        body: Body,
        centerXDp: Float,
        centerYDp: Float,
        omegaZ: Float,
        alphaZ: Float,
        dt: Float
    ) {
        val rxDp = mToDp(body.position.x) - centerXDp
        val ryDp = mToDp(body.position.y) - centerYDp
        val swirlScale = if (reduceMotion) 0.45f else 0.85f
        val centScale = if (reduceMotion) 0.35f else 0.65f
        val axDp = alphaZ * ryDp * swirlScale + omegaZ * omegaZ * rxDp * centScale
        val ayDp = -alphaZ * rxDp * swirlScale + omegaZ * omegaZ * ryDp * centScale
        val vel = body.linearVelocity
        body.linearVelocity = Vec2(vel.x + dpToM(axDp) * dt, vel.y + dpToM(ayDp) * dt)
        body.angularVelocity -= alphaZ * 0.16f * dt
    }

    private fun applyScatterToBody(
        body: Body,
        index: Int,
        nowSec: Float,
        shakeSpeedMag: Float,
        zRattleMag: Float,
        dt: Float
    ) {
        val seedAngle = index * 2.39996f + nowSec * 19f
        val scatterDp = (shakeSpeedMag * 3.2f + zRattleMag * 320f) * (if (reduceMotion) 0.4f else 1f)
        val vel = body.linearVelocity
        body.linearVelocity = Vec2(
            vel.x + dpToM(cos(seedAngle) * scatterDp) * dt,
            vel.y + dpToM(sin(seedAngle * 1.13f) * scatterDp) * dt
        )
        body.angularVelocity += sin(seedAngle * 0.77f) * (scatterDp * 0.014f) * dt
    }

    private fun applyRightingTorque(
        body: Body,
        index: Int,
        inPlaneMag: Float,
        baseAngularDamping: Float,
        dt: Float
    ) {
        val restAngleBias = ((index % 5) - 2) * 0.085f
        val theta = body.angle - restAngleBias
        val normGx = gravityUnitX / inPlaneMag
        val normGy = gravityUnitY / inPlaneMag
        val torque = (normGx * cos(theta) + normGy * sin(theta)) * 24f
        body.angularVelocity += torque * dt
        val speedDp = mToDp(hypot(body.linearVelocity.x, body.linearVelocity.y))
        if (speedDp < 42f) {
            body.angularDamping = max(baseAngularDamping, 0.95f)
        }
    }

    private fun postStepClampAndMeasureQuiet(): Boolean {
        var allQuiet = slotsById.isNotEmpty()
        val outer = JarCavityGeometry.cavityBoundsInScene(widthDp, heightDp)
        val minBoundX = outer.left + 4f
        val maxBoundX = outer.right - 4f
        val minBoundY = outer.top + 4f
        val maxBoundY = outer.bottom - 4f
        val maxSpeedM = dpToM(MAX_LINEAR_SPEED_DP)

        for (slot in slotsById.values) {
            val body = slot.body
            val vel = body.linearVelocity
            val speedM = hypot(vel.x, vel.y)
            if (speedM > maxSpeedM) {
                val scale = maxSpeedM / speedM
                body.linearVelocity = Vec2(vel.x * scale, vel.y * scale)
            }
            if (abs(body.angularVelocity) > MAX_ANGULAR_SPEED) {
                body.angularVelocity = if (body.angularVelocity > 0f) MAX_ANGULAR_SPEED else -MAX_ANGULAR_SPEED
            }

            val pxDp = mToDp(body.position.x)
            val pyDp = mToDp(body.position.y)
            if (pxDp !in minBoundX..maxBoundX || pyDp !in minBoundY..maxBoundY) {
                val rescued = JarCavityGeometry.clampScenePoint(
                    Offset(pxDp, pyDp),
                    widthDp,
                    heightDp,
                    safetyMarginDp * 0.72f
                )
                body.setTransform(Vec2(dpToM(rescued.x), dpToM(rescued.y)), body.angle)
            }

            val finalSpeedDp = mToDp(hypot(body.linearVelocity.x, body.linearVelocity.y))
            if (finalSpeedDp >= 6f || abs(body.angularVelocity) >= 0.25f) {
                allQuiet = false
            }
        }
        return allQuiet
    }

    private fun updateSettleAndSleep(dt: Float, allQuiet: Boolean) {
        val shakeMag = hypot(smoothedShakeX, smoothedShakeY)
        if (allQuiet && !touchDidDrag && scheduledPulses.isEmpty() && shakeMag < 2f) {
            settledDurationSec += dt
            if (settledDurationSec >= 0.75f && !hasSavedCurrentRest) {
                hasSavedCurrentRest = true
                onAutoSettle?.invoke(settledPieces())
            }
            if (settledDurationSec >= IDLE_SLEEP_DELAY_SEC && !isIdleSleeping) {
                enterIdleSleep()
            }
        } else {
            settledDurationSec = 0f
            if (!allQuiet) {
                hasSavedCurrentRest = false
            }
        }
    }

    private fun refreshRenderSnapshot() {
        val inPlaneMag = hypot(gravityUnitX, gravityUnitY)
        val shadowXDp = if (inPlaneMag > 0.12f) gravityUnitX * 3.2f else 0.7f
        val shadowYDp = if (inPlaneMag > 0.12f) gravityUnitY * 3.2f else -1.5f
        val shadowVec = Offset(shadowXDp, shadowYDp)

        val list = ArrayList<JarRenderNode>(slotsById.size)
        for (slot in slotsById.values) {
            val pos = slot.body.position
            list += JarRenderNode(
                id = slot.id,
                stickerId = slot.stickerId,
                centerSceneDp = Offset(mToDp(pos.x), mToDp(pos.y)),
                widthDp = slot.widthDp,
                heightDp = slot.heightDp,
                rotationRadians = slot.body.angle,
                shadowOffsetSceneDp = shadowVec
            )
        }
        cachedRenderList = list
        frameTick += 1L
    }

    private fun drainDueShakePulses(nowMs: Long) {
        if (scheduledPulses.isEmpty()) return
        val iterator = scheduledPulses.iterator()
        var stepIdx = 0
        while (iterator.hasNext()) {
            val pulse = iterator.next()
            if (nowMs >= pulse.triggerElapsedMs) {
                iterator.remove()
                applyPulseToAllBodies(pulse, stepIdx)
            }
            stepIdx += 1
        }
    }

    private fun applyPulseToAllBodies(pulse: ScheduledShakePulse, stepIdx: Int) {
        wakeAllBodies()
        var nodeIdx = 0
        for (slot in slotsById.values) {
            val body = slot.body
            val phase = ((nodeIdx + stepIdx) % 3 - 1) * 145f
            val jitterY = ((nodeIdx * 37) % 160) - 60f
            val curVxDp = mToDp(body.linearVelocity.x)
            val curVyDp = mToDp(body.linearVelocity.y)
            val nextVx = (curVxDp * 0.45f + pulse.vxDp + phase)
                .coerceIn(-MAX_LINEAR_SPEED_DP, MAX_LINEAR_SPEED_DP)
            val nextVy = (curVyDp * 0.45f + pulse.vyDp + jitterY)
                .coerceIn(-MAX_LINEAR_SPEED_DP, MAX_LINEAR_SPEED_DP)
            body.isAwake = true
            body.linearVelocity = Vec2(dpToM(nextVx), dpToM(nextVy))
            val spinSign = if (nodeIdx % 2 == 0) 1f else -0.85f
            body.angularVelocity = (body.angularVelocity + pulse.spinRad * spinSign)
                .coerceIn(-MAX_ANGULAR_SPEED, MAX_ANGULAR_SPEED)
            nodeIdx += 1
        }
        if (!quietMode) {
            PeelHaptics.soft(context, pulse.hapticIntensity)
        }
    }

    private fun clampAllBodiesInsideCavity() {
        val margin = safetyMarginDp * 0.85f
        for (slot in slotsById.values) {
            val cur = Offset(mToDp(slot.body.position.x), mToDp(slot.body.position.y))
            val clamped = JarCavityGeometry.clampScenePoint(cur, widthDp, heightDp, margin)
            slot.body.setTransform(Vec2(dpToM(clamped.x), dpToM(clamped.y)), slot.body.angle)
        }
    }

    private fun wakeAllBodies() {
        settledDurationSec = 0f
        hasSavedCurrentRest = false
        for (slot in slotsById.values) {
            slot.body.isAwake = true
        }
    }

    private fun enterIdleSleep() {
        if (!wantsSimulationActive || isIdleSleeping) return
        isIdleSleeping = true
        unregisterActiveSensors()
        registerLowPowerWakeSensor()
    }

    private fun wakeFromIdleSleep() {
        if (!isIdleSleeping) return
        isIdleSleeping = false
        settledDurationSec = 0f
        unregisterLowPowerSensor()
        refreshSensorExecutionState()
    }

    private fun refreshSensorExecutionState() {
        if (!wantsSimulationActive) {
            isIdleSleeping = false
            unregisterLowPowerSensor()
            unregisterActiveSensors()
            return
        }
        if (isIdleSleeping) {
            unregisterActiveSensors()
            registerLowPowerWakeSensor()
        } else {
            unregisterLowPowerSensor()
            registerActiveSensors()
        }
    }

    private fun registerActiveSensors() {
        val sm = sensorManager ?: return
        if (activeSensorsRegistered) return
        val grav = sm.getDefaultSensor(Sensor.TYPE_GRAVITY)
        val lin = sm.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
        val gyro = sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE)

        hasDedicatedGravity = grav != null && sm.registerListener(this, grav, SensorManager.SENSOR_DELAY_GAME)
        hasDedicatedLinearAccel = lin != null && sm.registerListener(this, lin, SensorManager.SENSOR_DELAY_GAME)
        if (gyro != null) {
            sm.registerListener(this, gyro, SensorManager.SENSOR_DELAY_GAME)
        }
        if (!hasDedicatedGravity || !hasDedicatedLinearAccel) {
            fallbackInitialized = false
            sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let { accel ->
                sm.registerListener(this, accel, SensorManager.SENSOR_DELAY_GAME)
            }
        }
        activeSensorsRegistered = true
    }

    private fun unregisterActiveSensors() {
        if (!activeSensorsRegistered) return
        sensorManager?.unregisterListener(this)
        activeSensorsRegistered = false
    }

    private fun registerLowPowerWakeSensor() {
        val sm = sensorManager ?: return
        if (lowPowerSensorRegistered) return
        val accel = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return
        hasSleepBaseline = false
        lowPowerSensorRegistered = sm.registerListener(this, accel, 250_000)
    }

    private fun unregisterLowPowerSensor() {
        if (!lowPowerSensorRegistered) return
        sensorManager?.unregisterListener(this)
        lowPowerSensorRegistered = false
        hasSleepBaseline = false
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (isIdleSleeping) {
            handleLowPowerWakeEvent(event)
            return
        }
        when (event.sensor.type) {
            Sensor.TYPE_GRAVITY -> ingestGravitySample(event.values[0], event.values[1], event.values[2])
            Sensor.TYPE_LINEAR_ACCELERATION -> ingestLinearAccelSample(event.values[0], event.values[1], event.values[2])
            Sensor.TYPE_GYROSCOPE -> {
                val rotZ = event.values[2]
                currentRotationRateZ = if (abs(rotZ) > 0.05f) rotZ else 0f
                if (abs(rotZ) > 0.22f) wakeAllBodies()
            }
            Sensor.TYPE_ACCELEROMETER -> ingestFallbackAccelerometer(event.values[0], event.values[1], event.values[2])
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        if (sensor == null) return
    }

    private fun handleLowPowerWakeEvent(event: SensorEvent) {
        if (event.sensor.type != Sensor.TYPE_ACCELEROMETER) return
        val gx = event.values[0] / EARTH_G
        val gy = event.values[1] / EARTH_G
        val gz = event.values[2] / EARTH_G
        if (!hasSleepBaseline) {
            sleepBaseX = gx
            sleepBaseY = gy
            sleepBaseZ = gz
            hasSleepBaseline = true
            return
        }
        val delta = sqrt(
            (gx - sleepBaseX) * (gx - sleepBaseX) +
                (gy - sleepBaseY) * (gy - sleepBaseY) +
                (gz - sleepBaseZ) * (gz - sleepBaseZ)
        )
        if (delta > 0.095f) {
            wakeFromIdleSleep()
            wakeAllBodies()
        }
    }

    private fun ingestFallbackAccelerometer(ax: Float, ay: Float, az: Float) {
        if (!fallbackInitialized) {
            fallbackLpX = ax
            fallbackLpY = ay
            fallbackLpZ = az
            fallbackInitialized = true
        } else {
            fallbackLpX = fallbackLpX * 0.82f + ax * 0.18f
            fallbackLpY = fallbackLpY * 0.82f + ay * 0.18f
            fallbackLpZ = fallbackLpZ * 0.82f + az * 0.18f
        }
        if (!hasDedicatedGravity) {
            ingestGravitySample(fallbackLpX, fallbackLpY, fallbackLpZ)
        }
        if (!hasDedicatedLinearAccel) {
            ingestLinearAccelSample(ax - fallbackLpX, ay - fallbackLpY, az - fallbackLpZ)
        }
    }

    private fun ingestGravitySample(rawX: Float, rawY: Float, rawZ: Float) {
        val devDownX = (-rawX / EARTH_G).coerceIn(-1.2f, 1.2f)
        val devDownY = (-rawY / EARTH_G).coerceIn(-1.2f, 1.2f)
        val screenG = mapDeviceToScreenYUp(devDownX, devDownY)
        val prevGx = gravityUnitX
        val prevGy = gravityUnitY
        gravityUnitX = screenG.x
        gravityUnitY = screenG.y
        gravityZ = (-rawZ / EARTH_G).coerceIn(-1f, 1f)
        if (hypot(gravityUnitX - prevGx, gravityUnitY - prevGy) > 0.010f) {
            wakeAllBodies()
        }
    }

    private fun ingestLinearAccelSample(rawX: Float, rawY: Float, rawZ: Float) {
        val inertDevX = -rawX / EARTH_G
        val inertDevY = -rawY / EARTH_G
        val uz = -rawZ / EARTH_G
        val screenU = mapDeviceToScreenYUp(inertDevX, inertDevY)
        val rawMag = hypot(screenU.x, screenU.y)

        val targetShakeX: Float
        val targetShakeY: Float
        if (rawMag > 0.022f) {
            val cleanScale = (rawMag - 0.022f) / rawMag
            val gain = if (reduceMotion) 26f else 54f
            val highGBoost = 1f + min(0.90f, max(0f, rawMag - 0.40f) * 0.75f)
            targetShakeX = screenU.x * cleanScale * gain * highGBoost
            targetShakeY = screenU.y * cleanScale * gain * highGBoost
        } else {
            targetShakeX = 0f
            targetShakeY = 0f
        }

        smoothedShakeX = smoothedShakeX * 0.30f + targetShakeX * 0.70f
        smoothedShakeY = smoothedShakeY * 0.30f + targetShakeY * 0.70f
        latestUserAccelZ = if (abs(uz) > 0.04f) uz else 0f

        val totalG = sqrt(rawMag * rawMag + uz * uz)
        if (totalG > 2.25f) {
            val now = SystemClock.elapsedRealtime()
            if (now - lastSensorShakeBurstMs > 650L) {
                lastSensorShakeBurstMs = now
                applySimulatedShakeBurst()
                return
            }
        }
        if (rawMag > 0.032f || abs(uz) > 0.25f) {
            wakeAllBodies()
        }
    }

    private fun mapDeviceToScreenYUp(devX: Float, devY: Float): Offset =
        when (currentDisplayRotation()) {
            Surface.ROTATION_90 -> Offset(devY, -devX)
            Surface.ROTATION_180 -> Offset(-devX, -devY)
            Surface.ROTATION_270 -> Offset(-devY, devX)
            else -> Offset(devX, devY)
        }

    private fun currentDisplayRotation(): Int {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            runCatching { context.display?.rotation }
                .getOrNull()
                ?.let { return it }
        }
        val wm = appContext.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
        @Suppress("DEPRECATION")
        return wm?.defaultDisplay?.rotation ?: Surface.ROTATION_0
    }

    private fun hitTestTopSticker(sceneDp: Offset): String? {
        val entries = slotsById.values.toList()
        for (i in entries.lastIndex downTo 0) {
            val slot = entries[i]
            val bx = mToDp(slot.body.position.x)
            val by = mToDp(slot.body.position.y)
            val hitRadius = max(slot.widthDp, slot.heightDp) * 0.54f
            if (hypot(sceneDp.x - bx, sceneDp.y - by) <= hitRadius) {
                return slot.id
            }
        }
        return null
    }

    private fun stirBodiesNearFinger(sceneDp: Offset) {
        val brushRadius = nominalStickerSideDp * 0.78f
        for (slot in slotsById.values) {
            val bx = mToDp(slot.body.position.x)
            val by = mToDp(slot.body.position.y)
            val dist = hypot(bx - sceneDp.x, by - sceneDp.y)
            if (dist < brushRadius) {
                val falloff = max(0.25f, 1f - dist / brushRadius)
                val curVx = mToDp(slot.body.linearVelocity.x)
                val curVy = mToDp(slot.body.linearVelocity.y)
                val nextVx = (curVx * 0.55f + touchVelXDp * 0.48f * falloff).coerceIn(-1450f, 1450f)
                val nextVy = (curVy * 0.55f + touchVelYDp * 0.48f * falloff).coerceIn(-1450f, 1450f)
                slot.body.isAwake = true
                slot.body.linearVelocity = Vec2(dpToM(nextVx), dpToM(nextVy))
            }
        }
    }

    private fun hopTappedBody(recordId: String) {
        val slot = slotsById[recordId] ?: return
        slot.body.isAwake = true
        val upXDp = -gravityUnitX * 260f + ((Random.nextFloat() * 190f) - 95f)
        val upYDp = -gravityUnitY * 260f + 120f
        val cur = slot.body.linearVelocity
        slot.body.linearVelocity = Vec2(cur.x + dpToM(upXDp), cur.y + dpToM(upYDp))
        slot.body.angularVelocity += (Random.nextFloat() * 8.4f) - 4.2f
    }

    private fun applyGlassTapRipple(tapDp: Offset) {
        wakeAllBodies()
        if (!quietMode) PeelHaptics.soft(context, 0.45f)
        val againstGx = -gravityUnitX
        val againstGy = -gravityUnitY
        for (slot in slotsById.values) {
            val bx = mToDp(slot.body.position.x)
            val by = mToDp(slot.body.position.y)
            val dx = bx - tapDp.x
            val dy = by - tapDp.y
            val dist = max(32f, hypot(dx, dy))
            val strength = min(420f, 18000f / dist)
            val addVx = (dx / dist) * strength * 0.55f + againstGx * strength * 0.75f +
                ((Random.nextFloat() * 140f) - 70f)
            val addVy = (dy / dist) * strength * 0.55f + againstGy * strength * 0.90f
            val cur = slot.body.linearVelocity
            slot.body.isAwake = true
            slot.body.linearVelocity = Vec2(cur.x + dpToM(addVx), cur.y + dpToM(addVy))
            slot.body.angularVelocity += (Random.nextFloat() * 11f) - 5.5f
        }
    }

    private fun clearTouchTracking() {
        grabbedSlotId = null
        touchDidDrag = false
        touchVelXDp = 0f
        touchVelYDp = 0f
    }

    override fun beginContact(contact: Contact) {
        if (!contact.isTouching) return
    }

    override fun endContact(contact: Contact) {
        if (contact.isTouching) return
    }

    override fun preSolve(contact: Contact, oldManifold: Manifold) {
        if (oldManifold.pointCount < 0) return
    }

    override fun postSolve(contact: Contact, impulse: ContactImpulse) {
        if (quietMode) return
        val now = SystemClock.elapsedRealtime()
        if (now - sceneStartElapsedMs <= 380L) return

        var totalImpulse = 0f
        val pointCount = contact.manifold?.pointCount ?: impulse.normalImpulses.size
        val count = min(pointCount, impulse.normalImpulses.size)
        for (i in 0 until count) {
            totalImpulse += max(0f, impulse.normalImpulses[i])
        }
        if (totalImpulse <= 0.002f) return

        val bodyA = contact.fixtureA.body
        val bodyB = contact.fixtureB.body
        val hitWall = bodyA.userData == WALL_USER_DATA || bodyB.userData == WALL_USER_DATA
        val massA = bodyA.mass
        val massB = bodyB.mass
        val refMass = if (massA > 0f && massB > 0f) {
            min(massA, massB)
        } else {
            max(0.02f, max(massA, massB))
        }
        val deltaV = totalImpulse / max(0.015f, refMass)
        val threshold = if (hitWall) 1.65f else 2.10f
        if (deltaV < threshold) return

        val minIntervalMs = if (deltaV > 4.5f) 55L else 85L
        if (now - lastHapticElapsedMs < minIntervalMs) return
        lastHapticElapsedMs = now

        if (hitWall && deltaV > 4.8f) {
            PeelHaptics.ratchetTick(context)
        } else {
            val intensity = ((deltaV - threshold) / 5.2f + 0.22f).coerceIn(0.22f, 0.92f)
            PeelHaptics.soft(context, intensity)
        }
    }

    companion object {
        const val MAX_PHYSICS_STICKERS: Int = 45
        private const val WALL_USER_DATA = "__jar_wall__"
        private const val PTM: Float = 150f
        private const val EARTH_G: Float = 9.80665f
        private const val BASE_GRAVITY_MAG: Float = 17.5f
        private const val MAX_LINEAR_SPEED_DP: Float = 1850f
        private const val MAX_ANGULAR_SPEED: Float = 18.0f
        private const val IDLE_SLEEP_DELAY_SEC: Float = 1.5f
        private const val VELOCITY_ITERATIONS: Int = 8
        private const val POSITION_ITERATIONS: Int = 3

        private fun dpToM(dp: Float): Float = dp / PTM
        private fun mToDp(m: Float): Float = m * PTM

        fun uprightClampedRotation(raw: Double, index: Int): Double {
            val fallback = ((index % 5) - 2) * 0.11
            if (!raw.isFinite()) return fallback
            var wrapped = raw % (PI * 2.0)
            if (wrapped > PI) wrapped -= PI * 2.0
            if (wrapped < -PI) wrapped += PI * 2.0
            return if (abs(wrapped) > PI * 0.48) fallback else wrapped
        }

        fun defaultInteriorPlacement(index: Int): Triple<Double, Double, Double> {
            val col = index % 4
            val row = (index / 4) % 6
            val x = (0.21 + col * 0.19 + (if (row % 2 == 0) 0.0 else 0.04)).coerceIn(0.12, 0.88)
            val y = (0.10 + row * 0.13).coerceIn(0.08, 0.88)
            val rot = ((index % 5) - 2) * 0.11
            return Triple(x, y, rot)
        }

        fun isValidNormalizedPosition(x: Double, y: Double): Boolean =
            x.isFinite() && y.isFinite() && x in 0.03..0.97 && y in 0.03..0.97
    }
}
