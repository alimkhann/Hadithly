package com.hadithly.app.features.reader

import android.graphics.Bitmap
import android.graphics.Paint
import android.graphics.Path
import android.graphics.LinearGradient
import android.graphics.Shader
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

internal class ReaderCurlTouch {
    var start by mutableStateOf<Offset?>(null)
    var current by mutableStateOf<Offset?>(null)
    var pressed by mutableStateOf(false)
    var releasedProgress by mutableStateOf<Float?>(null)
}

private const val MeshColumns = 32
private const val MeshRows = 24

private fun curlRadius(width: Float, distance: Float): Float =
    minOf(width * 0.16f, distance / PI.toFloat()).coerceAtLeast(0.01f)

private fun curlRadiusAt(baseRadius: Float, height: Float, startY: Float, y: Float): Float {
    val cornerWeight = abs(startY / height * 2f - 1f).coerceIn(0f, 1f)
    val awayFromCorner = if (startY < height / 2f) y - startY else startY - y
    val scale = (1f - cornerWeight * 0.7f * awayFromCorner / height).coerceIn(0.3f, 1.3f)
    return baseRadius * scale
}

@Composable
internal fun rememberReaderCurlMesh(
    active: Boolean,
    fromLeft: Boolean,
    movingForward: Boolean,
    touch: ReaderCurlTouch,
    background: Color,
    progress: () -> Float,
): Modifier {
    val layer = rememberGraphicsLayer()
    var bitmap by remember(active) { mutableStateOf<Bitmap?>(null) }
    var recorded by remember(active) { mutableStateOf(false) }
    val vertices = remember { FloatArray((MeshColumns + 1) * (MeshRows + 1) * 2) }
    val backVertices = remember { FloatArray((MeshColumns + 1) * (MeshRows + 1) * 2) }
    val paint = remember { Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG) }
    val backPaint = remember { Paint(Paint.ANTI_ALIAS_FLAG) }
    val backTexturePaint = remember { Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply { alpha = 40 } }
    val shadowPaint = remember { Paint(Paint.ANTI_ALIAS_FLAG) }
    val frontPath = remember { Path() }
    val backPath = remember { Path() }
    val shadowPath = remember { Path() }
    val backColor = remember(background) {
        if (background.luminance() < 0.3f) lerp(background, Color.White, 0.1f) else background
    }
    LaunchedEffect(active, recorded) {
        if (active && recorded) {
            bitmap = layer.toImageBitmap().asAndroidBitmap()
            ReaderCurlPrototype.observedMeshReady = true
        }
    }
    return Modifier.drawWithContent {
        if (!active) {
            drawContent()
            return@drawWithContent
        }
        ReaderCurlPrototype.observedMeshActive = true
        if (!recorded && size.width > 0f && size.height > 0f) {
            layer.record { this@drawWithContent.drawContent() }
            recorded = true
            ReaderCurlPrototype.observedMeshRecorded = true
        }
        val image = bitmap
        if (image == null) {
            drawLayer(layer)
        } else {
            val amount = kotlin.math.abs(progress()).coerceIn(0f, 1f)
            val touchStart = touch.start ?: Offset(if (fromLeft) size.width else 0f, size.height)
            val down = Offset(if (fromLeft) size.width else 0f, touchStart.y)
            val current = touch.current ?: touchStart
            val originalDx = current.x - touchStart.x
            val direction = if (fromLeft) -1f else 1f
            val magnitude = curlDragMagnitude(size.width, amount, movingForward, originalDx * direction, touch.pressed, touch.releasedProgress)
            val dx = direction * magnitude
            val dy = curlDragVertical(current.y - touchStart.y, amount, movingForward, touch.pressed, touch.releasedProgress)
            ReaderCurlPrototype.observedMeshDragX = dx
            ReaderCurlPrototype.observedMeshDragY = dy
            val drag = Offset(dx, dy)
            fillCurlVertices(vertices, size.width, size.height, down, drag)
            val canvas = drawContext.canvas.nativeCanvas
            if (buildCurlFrontPath(frontPath, size.width, size.height, down, drag)) {
                val saveCount = canvas.save()
                canvas.clipPath(frontPath)
                canvas.drawBitmapMesh(image, MeshColumns, MeshRows, vertices, 0, null, 0, paint)
                canvas.restoreToCount(saveCount)
            }
            drawCurlBack(canvas, image, backVertices, backPath, shadowPath, backPaint, shadowPaint, backTexturePaint, size.width, size.height, down, drag, backColor.toArgb())
            ReaderCurlPrototype.observedMeshDrawn = true
        }
    }
}

internal fun curlDragMagnitude(
    width: Float,
    amount: Float,
    movingForward: Boolean,
    fingerTowardTurn: Float,
    pressed: Boolean,
    releasedProgress: Float?,
): Float {
    val held = (if (movingForward) fingerTowardTurn else width + fingerTowardTurn).coerceIn(0f, width)
    if (pressed) return held
    val release = releasedProgress ?: return amount * width
    val releasedAmount = if (movingForward) abs(release) else 1f - abs(release)
    val fraction = curlReleaseWeight(amount, releasedAmount)
    return (amount * width + (held - releasedAmount * width) * fraction).coerceIn(0f, width)
}

internal fun curlDragVertical(
    fingerDisplacement: Float,
    amount: Float,
    movingForward: Boolean,
    pressed: Boolean,
    releasedProgress: Float?,
): Float {
    if (pressed) return fingerDisplacement
    val release = releasedProgress ?: return 0f
    val releasedAmount = if (movingForward) abs(release) else 1f - abs(release)
    return fingerDisplacement * curlReleaseWeight(amount, releasedAmount)
}

private fun curlReleaseWeight(amount: Float, releasedAmount: Float): Float =
    (if (amount < releasedAmount) {
        if (releasedAmount > 0f) amount / releasedAmount else 0f
    } else {
        if (releasedAmount < 1f) (1f - amount) / (1f - releasedAmount) else 0f
    }).coerceIn(0f, 1f)

private fun curlFrontDistance(distance: Float, radius: Float): Float {
    val front = maxOf(distance, -PI.toFloat() * radius * .5f)
    // Keep hidden mesh cells from collapsing and reversing; the front clip hides this extension.
    return if (front >= 0f) front else radius * sin(front / radius) + .1f * (distance - front)
}

private fun clipCurlPage(width: Float, height: Float, keepFront: Boolean, boundary: (Offset) -> Float): List<Offset> {
    val corners = listOf(Offset.Zero, Offset(width, 0f), Offset(width, height), Offset(0f, height))
    val clipped = ArrayList<Offset>(6)
    var previous = corners.last()
    var previousDistance = boundary(previous)
    fun inside(value: Float) = if (keepFront) value >= 0f else value <= 0f
    for (current in corners) {
        val currentDistance = boundary(current)
        if (inside(previousDistance) != inside(currentDistance)) {
            val fraction = previousDistance / (previousDistance - currentDistance)
            clipped.add(previous + (current - previous) * fraction)
        }
        if (inside(currentDistance)) clipped.add(current)
        previous = current
        previousDistance = currentDistance
    }
    return clipped
}

private fun traceCurlPath(path: Path, clipped: List<Offset>, project: (Offset) -> Offset): Boolean {
    if (clipped.size < 3) return false
    path.reset()
    val first = project(clipped.first())
    path.moveTo(first.x, first.y)
    for (i in clipped.indices) {
        val a = clipped[i]
        val b = clipped[(i + 1) % clipped.size]
        for (step in 1..12) {
            val point = project(a + (b - a) * (step / 12f))
            path.lineTo(point.x, point.y)
        }
    }
    path.close()
    return true
}

private fun buildCurlFrontPath(path: Path, width: Float, height: Float, start: Offset, drag: Offset): Boolean {
    val distance = hypot(drag.x, drag.y)
    if (distance < 1f) {
        path.reset()
        path.addRect(0f, 0f, width, height, Path.Direction.CW)
        return true
    }
    val normal = drag / distance
    val radius = curlRadius(width, distance)
    val crease = start + drag * .5f + normal * (PI.toFloat() * radius * .5f)
    val target = start + drag
    fun signed(point: Offset) = (point.x - crease.x) * normal.x + (point.y - crease.y) * normal.y
    fun boundary(point: Offset) = signed(point) + PI.toFloat() * curlRadiusAt(radius, height, start.y, point.y) * .5f
    fun project(point: Offset): Offset {
        val r = curlRadiusAt(radius, height, start.y, point.y)
        val d = signed(point)
        val front = maxOf(d, -PI.toFloat() * r * .5f)
        val projected = curlFrontDistance(d, r)
        val lift = if (front < 0f) r * (1f - cos(front / r)) else 0f
        val scale = 1f + lift / (height * 3f).coerceAtLeast(1f)
        val displaced = point + normal * (projected - d)
        return target + (displaced - target) * scale
    }
    val clipped = clipCurlPage(width, height, keepFront = true, boundary = ::boundary)
    return traceCurlPath(path, clipped, ::project)
}

private fun drawCurlShadow(
    canvas: android.graphics.Canvas,
    paint: Paint,
    pagePath: Path,
    shadowPath: Path,
    width: Float,
    height: Float,
    start: Offset,
    drag: Offset,
) {
    val distance = hypot(drag.x, drag.y)
    if (distance < 1f) return
    val normal = drag / distance
    val radius = curlRadius(width, distance)
    val crease = start + drag * .5f + normal * (PI.toFloat() * radius * .5f)
    val edge = crease - normal * radius
    val spread = maxOf(radius * .08f, width * .008f)
    val begin = edge + normal * spread
    val end = edge - normal * spread
    paint.shader = LinearGradient(
        begin.x, begin.y, end.x, end.y,
        intArrayOf(0x00000000, 0x18000000, 0x00000000),
        floatArrayOf(0f, .5f, 1f), Shader.TileMode.CLAMP,
    )
    shadowPath.set(pagePath)
    shadowPath.offset(-normal.x * spread, -normal.y * spread)
    val saveCount = canvas.save()
    canvas.clipPath(shadowPath)
    canvas.drawRect(0f, 0f, width, height, paint)
    canvas.restoreToCount(saveCount)
    paint.shader = null
}

private fun drawCurlBack(
    canvas: android.graphics.Canvas,
    image: Bitmap,
    vertices: FloatArray,
    path: Path,
    shadowPath: Path,
    paint: Paint,
    shadowPaint: Paint,
    texturePaint: Paint,
    width: Float,
    height: Float,
    start: Offset,
    drag: Offset,
    background: Int,
) {
    val distance = hypot(drag.x, drag.y)
    if (distance < 1f) return
    val normal = drag / distance
    val radius = curlRadius(width, distance)
    val crease = start + drag * .5f + normal * (PI.toFloat() * radius * .5f)
    fun signed(p: Offset) = (p.x - crease.x) * normal.x + (p.y - crease.y) * normal.y
    fun boundaryDistance(p: Offset) = signed(p) + PI.toFloat() * curlRadiusAt(radius, height, start.y, p.y) * .5f
    val clipped = clipCurlPage(width, height, keepFront = false, boundary = ::boundaryDistance)
    val projection = CurlBackProjection(width, height, start, drag)
    if (!traceCurlPath(path, clipped, projection::project)) return
    fun project(point: Offset): Offset = projection.project(point)
    drawCurlShadow(canvas, shadowPaint, path, shadowPath, width, height, start, drag)
    paint.shader = null
    paint.color = background
    canvas.drawPath(path, paint)
    var index = 0
    for (row in 0..MeshRows) {
        for (column in 0..MeshColumns) {
            val point = project(Offset(width * column / MeshColumns, height * row / MeshRows))
            vertices[index++] = point.x
            vertices[index++] = point.y
        }
    }
    val saveCount = canvas.save()
    canvas.clipPath(path)
    canvas.drawBitmapMesh(image, MeshColumns, MeshRows, vertices, 0, null, 0, texturePaint)
    canvas.restoreToCount(saveCount)
    val edge = crease - normal * radius
    val shadeEnd = edge + normal * (radius * 3f)
    paint.shader = LinearGradient(
        edge.x, edge.y, shadeEnd.x, shadeEnd.y,
        intArrayOf(0x52000000, 0x18000000, 0x00000000),
        floatArrayOf(0f, 0.35f, 1f), Shader.TileMode.CLAMP,
    )
    paint.color = android.graphics.Color.WHITE
    canvas.drawPath(path, paint)
    paint.shader = null
}

private class CurlBackProjection(width: Float, private val height: Float, private val start: Offset, drag: Offset) {
    private val distance = hypot(drag.x, drag.y)
    private val normal = drag / distance
    private val radius = curlRadius(width, distance)
    private val crease = start + drag * .5f + normal * (PI.toFloat() * radius * .5f)
    private val edgeTarget = start + drag

    fun project(point: Offset): Offset {
        val signed = (point.x - crease.x) * normal.x + (point.y - crease.y) * normal.y
        val localRadius = curlRadiusAt(radius, height, start.y, point.y)
        val d = minOf(signed, -PI.toFloat() * localRadius * .5f)
        val projected = if (d >= -PI.toFloat() * localRadius) localRadius * sin(d / localRadius) else -d - PI.toFloat() * localRadius
        val lift = if (d >= -PI.toFloat() * localRadius) localRadius * (1f - cos(d / localRadius)) else 2f * localRadius
        val perspective = 1f + lift / (height * 3f).coerceAtLeast(1f)
        val unfolded = point + normal * (projected - signed)
        return edgeTarget + (unfolded - edgeTarget) * perspective
    }
}

internal fun projectCurlBackPoint(point: Offset, width: Float, height: Float, start: Offset, drag: Offset): Offset =
    CurlBackProjection(width, height, start, drag).project(point)

internal fun fillCurlVertices(vertices: FloatArray, width: Float, height: Float, start: Offset, drag: Offset) {
    val distance = hypot(drag.x, drag.y)
    val nx = if (distance > 0.01f) drag.x / distance else 1f
    val ny = if (distance > 0.01f) drag.y / distance else 0f
    val radius = curlRadius(width, distance)
    val crease = start + drag * 0.5f + Offset(nx, ny) * (PI.toFloat() * radius * 0.5f)
    val edgeTarget = start + drag
    var index = 0
    for (row in 0..MeshRows) {
        val y = height * row / MeshRows
        val localRadius = curlRadiusAt(radius, height, start.y, y)
        for (column in 0..MeshColumns) {
            val x = width * column / MeshColumns
            val distanceFromCrease = (x - crease.x) * nx + (y - crease.y) * ny
            val frontDistance = distanceFromCrease.coerceAtLeast(-PI.toFloat() * localRadius * 0.5f)
            val projected = curlFrontDistance(distanceFromCrease, localRadius)
            val lift = if (frontDistance < 0f) localRadius * (1f - cos(frontDistance / localRadius)) else 0f
            val perspective = 1f + lift / (height * 3f).coerceAtLeast(1f)
            val offset = projected - distanceFromCrease
            vertices[index++] = (x + nx * offset - edgeTarget.x) * perspective + edgeTarget.x
            vertices[index++] = (y + ny * offset - edgeTarget.y) * perspective + edgeTarget.y
        }
    }
}
