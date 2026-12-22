const vertexSource = `
attribute vec2 position;
varying vec2 uv;
void main() {
    uv = vec2(position.x + 1.0, 1.0 - position.y) * 0.5;
    gl_Position = vec4(position, 0.0, 1.0);
}`

const fragmentSource = `
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif
uniform sampler2D page;
uniform vec2 viewport;
uniform float progress;
uniform float originY;
uniform bool fromRight;
varying vec2 uv;
const float PI = 3.14159265;

vec2 texCoord(vec2 point, float height) {
    return vec2(fromRight ? point.x : 1.0 - point.x, point.y / height);
}
bool onPaper(vec2 point, float height) {
    return point.x >= 0.0 && point.x <= 1.0 &&
        point.y >= 0.0 && point.y <= height;
}

void main() {
    if (progress == 0.0) {
        gl_FragColor = texture2D(page, uv);
        return;
    }
    float height = viewport.y / viewport.x;
    vec2 point = vec2(fromRight ? uv.x : 1.0 - uv.x, uv.y * height);
    // Changing the touch height tilts the cylinder around the chosen corner.
    vec2 normal = normalize(vec2(1.0, (originY - 0.5) * 0.72));
    float tilt = normal.y * height;
    float farEdge = normal.x + max(tilt, 0.0);
    float nearEdge = min(tilt, 0.0);
    float radius = max(0.006, 0.105 * sin(PI * progress));
    float crease = mix(farEdge + radius, nearEdge - radius, progress);
    float distance = dot(point, normal) - crease;
    vec2 tangent = point - normal * distance;
    float pixel = 1.0 / viewport.x;

    if (distance >= radius) {
        float shadow = 0.30 * (1.0 - smoothstep(0.0, radius * 0.95, distance - radius));
        float strength = min(1.0, 12.0 * min(progress, 1.0 - progress));
        gl_FragColor = vec4(0.0, 0.0, 0.0, shadow * strength);
        return;
    }

    // A cylinder projects paper arc length r * theta onto r * sin(theta).
    // Its return arc can cover the live front face. Look it up first.
    float theta = asin(clamp(distance / radius, 0.0, 1.0));
    float backArc = radius * (PI - theta) - min(distance, 0.0);
    vec2 paperPoint = tangent + normal * backArc;
    bool back = onPaper(paperPoint, height);
    if (!back) paperPoint = distance <= 0.0 ? point : tangent + normal * radius * theta;

    if (!onPaper(paperPoint, height)) {
        gl_FragColor = vec4(0.0);
        return;
    }
    vec4 ink = texture2D(page, texCoord(paperPoint, height));
    float roundness = cos(theta);
    if (back) {
        vec3 paper = (texture2D(page, vec2(0.01, 0.05)).rgb +
            texture2D(page, vec2(0.99, 0.95)).rgb) * 0.5;
        // The curved paper shows a faint reversal of the printed side.
        ink.rgb = mix(paper, ink.rgb, 0.19) * (0.72 + 0.25 * roundness);
    } else {
        ink.rgb *= 0.68 + 0.32 * roundness;
    }
    ink.a *= smoothstep(0.0, pixel, radius - distance);
    gl_FragColor = ink;
}`

// Clip the stationary half at native scale. Past the spine reveal the live
// destination under a shadow instead of showing reversed text on the back.
function createSpreadTurn(layer, image) {
    const leaf = layer.ownerDocument.createElement('canvas');
    const shade = layer.ownerDocument.createElement('div');
    leaf.width = image.width;
    leaf.height = image.height;
    const ctx = leaf.getContext('2d');
    if (!ctx) return null;
    ctx.drawImage(image, 0, 0);
    for (const face of [image, leaf, shade]) {
        Object.assign(face.style, { position: 'absolute', top: '0', left: '0', width: '100%', height: '100%' });
    }
    layer.style.overflow = 'hidden';
    layer.append(image, leaf, shade);
    let disposed = false;
    return {
        draw(progress, fromRight) {
            if (disposed || !Number.isFinite(progress)) return false;
            const amount = Math.max(0, Math.min(1, progress));
            const angle = amount * Math.PI;
            const turn = fromRight ? -angle : angle;
            const back = Math.max(0, -Math.cos(angle));
            const covered = 50 + 50 * back;
            image.style.clipPath = fromRight
                ? `inset(0 ${covered}% 0 0)` : `inset(0 0 0 ${covered}%)`;
            leaf.style.clipPath = fromRight ? 'inset(0 0 0 50%)' : 'inset(0 50% 0 0)';
            leaf.style.visibility = amount >= .5 ? 'hidden' : 'visible';
            leaf.style.transform = `perspective(200vw) rotateY(${turn}rad)`;
            const side = fromRight ? 'right' : 'left';
            shade.style.background = `linear-gradient(to ${side}, transparent 49.9%, rgba(0,0,0,.38) 50%, rgba(0,0,0,.06) 72%, rgba(255,255,255,.18) 96%, rgba(0,0,0,.20))`;
            shade.style.opacity = String(Math.sin(angle));
            shade.style.transform = amount < .5 ? leaf.style.transform : `scaleX(${-back})`;
            return true;
        },
        dispose() {
            disposed = true;
            leaf.width = leaf.height = image.width = image.height = 0;
        },
    };
}

export function createPageCurl(canvas, image, spread = false) {
    if (spread) return createSpreadTurn(canvas, image);
    const { width, height } = canvas;
    let gl;
    try {
        gl = canvas.getContext('webgl', {
            alpha: true, premultipliedAlpha: false, antialias: false,
            depth: false, stencil: false, preserveDrawingBuffer: true,
        });
    } catch (_) { return null; }
    if (!gl || !width || !height) return null;

    let program, vertices, texture, disposed = false;
    const shaders = [];
    const dispose = () => {
        if (disposed) return;
        disposed = true;
        if (texture) gl.deleteTexture(texture);
        if (vertices) gl.deleteBuffer(vertices);
        if (program) gl.deleteProgram(program);
        for (const shader of shaders) gl.deleteShader(shader);
        gl.getExtension?.('WEBGL_lose_context')?.loseContext();
    };
    try {
        program = gl.createProgram();
        if (!program) throw new Error('Page curl program unavailable');
        for (const [type, source] of [[gl.VERTEX_SHADER, vertexSource], [gl.FRAGMENT_SHADER, fragmentSource]]) {
            const shader = gl.createShader(type);
            if (!shader) throw new Error('Page curl shader unavailable');
            shaders.push(shader);
            gl.shaderSource(shader, source);
            gl.compileShader(shader);
            if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS))
                throw new Error('Page curl shader unsupported');
            gl.attachShader(program, shader);
        }
        gl.linkProgram(program);
        if (!gl.getProgramParameter(program, gl.LINK_STATUS))
            throw new Error('Page curl program unsupported');
        for (const shader of shaders.splice(0)) gl.deleteShader(shader);
        gl.useProgram(program);

        vertices = gl.createBuffer();
        texture = gl.createTexture();
        if (!vertices || !texture) throw new Error('Page curl resources unavailable');
        gl.bindBuffer(gl.ARRAY_BUFFER, vertices);
        gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
        const position = gl.getAttribLocation(program, 'position');
        gl.enableVertexAttribArray(position);
        gl.vertexAttribPointer(position, 2, gl.FLOAT, false, 0, 0);

        gl.activeTexture(gl.TEXTURE0);
        gl.bindTexture(gl.TEXTURE_2D, texture);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, image);
        if (gl.getError() !== gl.NO_ERROR) throw new Error('Page curl texture unavailable');
        gl.uniform1i(gl.getUniformLocation(program, 'page'), 0);
        gl.uniform2f(gl.getUniformLocation(program, 'viewport'), width, height);
        const progressUniform = gl.getUniformLocation(program, 'progress');
        const sideUniform = gl.getUniformLocation(program, 'fromRight');
        const originUniform = gl.getUniformLocation(program, 'originY');
        gl.viewport(0, 0, width, height);
        gl.clearColor(0, 0, 0, 0);

        return {
            draw(progress, fromRight, originY = 0.5) {
                if (disposed || gl.isContextLost() || canvas.width !== width || canvas.height !== height)
                    return false;
                if (!Number.isFinite(progress) || !Number.isFinite(originY)) return false;
                const amount = Math.max(0, Math.min(1, progress));
                gl.clear(gl.COLOR_BUFFER_BIT);
                if (amount < 1) {
                    gl.uniform1f(progressUniform, amount);
                    gl.uniform1i(sideUniform, fromRight ? 1 : 0);
                    gl.uniform1f(originUniform, Math.max(0, Math.min(1, originY)));
                    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
                }
                return true;
            },
            dispose,
        };
    } catch (_) {
        dispose();
        return null;
    }
}
