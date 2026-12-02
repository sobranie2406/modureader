import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(new URL('../assets/foliate-js/src/page-curl.js', import.meta.url), 'utf8');
const { createPageCurl } = await import(`data:text/javascript;base64,${Buffer.from(source).toString('base64')}`);

function webglFixture({compiles = true, links = true, textureError = 0} = {}) {
  const calls = [], uniforms = new Map();
  let lost = false;
  const gl = new Proxy({
    NO_ERROR: 0,
    createProgram: () => 'program',
    createBuffer: () => 'buffer',
    createTexture: () => 'texture',
    createShader: type => type,
    getShaderParameter: () => compiles,
    getProgramParameter: () => links,
    getAttribLocation: () => 0,
    getUniformLocation: (_, name) => name,
    getError: () => textureError,
    getExtension: () => null,
    isContextLost: () => lost,
    uniform1f: (name, value) => uniforms.set(name, value),
    uniform1i: (name, value) => uniforms.set(name, value),
  }, {
    get(target, key) {
      return target[key] ?? (/^[A-Z][A-Z_\d]*$/.test(key)
        ? key
        : (...args) => calls.push([key, ...args]));
    },
  });
  const canvas = {width: 600, height: 800, getContext: () => gl};
  return {canvas, uniforms, lose() { lost = true; },
    args: name => calls.filter(call => call[0] === name).map(call => call.slice(1))};
}

test('curl uses the outgoing page as a texture and tracks both edges and touch height', () => {
  const f = webglFixture();
  const image = {};
  const curl = createPageCurl(f.canvas, image);
  assert.ok(curl);
  assert.equal(f.args('texImage2D').length, 1);
  assert.equal(f.args('texImage2D')[0].at(-1), image);
  assert.deepEqual(f.args('viewport'), [[0, 0, 600, 800]]);

  assert.equal(curl.draw(-1, true), true);
  assert.equal(f.uniforms.get('progress'), 0);
  assert.equal(f.uniforms.get('fromRight'), 1);
  assert.equal(f.uniforms.get('originY'), .5);
  assert.equal(curl.draw(.4, false, 2), true);
  assert.equal(f.uniforms.get('progress'), .4);
  assert.equal(f.uniforms.get('fromRight'), 0);
  assert.equal(f.uniforms.get('originY'), 1);

  // A complete turn exposes the incoming page by clearing the outgoing layer.
  assert.equal(curl.draw(1, true, 0), true);
  assert.equal(f.args('clear').length, 3);
  assert.equal(f.args('drawArrays').length, 2);
  curl.dispose();
});

test('invalid draws and GPU failures leave the caller free to use the normal page turn', () => {
  assert.equal(createPageCurl({width: 600, height: 800, getContext: () => null}, {}), null);
  for (const options of [{compiles: false}, {links: false}, {textureError: 1}]) {
    const f = webglFixture(options);
    assert.equal(createPageCurl(f.canvas, {}), null);
    assert.deepEqual(f.args('deleteProgram'), [['program']]);
    assert.equal(f.args('deleteShader').length, options.compiles === false ? 1 : 2);
    assert.equal(f.args('deleteTexture').length, options.textureError ? 1 : 0);
  }

  const f = webglFixture();
  const curl = createPageCurl(f.canvas, {});
  assert.equal(curl.draw(NaN, true), false);
  f.canvas.width++;
  assert.equal(curl.draw(.3, true), false);
  f.canvas.width--;
  f.lose();
  assert.equal(curl.draw(.3, true), false);
  curl.dispose();
  curl.dispose();
  assert.equal(f.args('clear').length, 0);
  assert.deepEqual(f.args('deleteTexture'), [['texture']]);
  assert.deepEqual(f.args('deleteBuffer'), [['buffer']]);
  assert.deepEqual(f.args('deleteProgram'), [['program']]);
});
