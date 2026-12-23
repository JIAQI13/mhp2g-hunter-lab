// Node 24: node tools/humanoit_portrait.mjs
// Private, static portrait. Import the procedural parts, never the studio or a preset.
import assert from 'node:assert/strict';
import { mkdir, writeFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { dirname, join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { crc32, deflateSync } from 'node:zlib';

const local = path => import(pathToFileURL(join(homedir(), 'humanoit', path)).href);
const T = await local('node_modules/three/build/three.module.js');
const { mergeGeometries, mergeVertices } = await local('node_modules/three/examples/jsm/utils/BufferGeometryUtils.js');
const { createAnimeSurface } = await local('src/portrait/anime-surface.js');
const { createAnimeEyes } = await local('src/portrait/anime-eyes.js');
const { createAnimeMouth } = await local('src/portrait/anime-mouth.js');
const { smoothstep, lerp } = T.MathUtils;
const bell = x => Math.exp(-x * x);

// Paint in sRGB. The aperture, not a painted mask, clips the iris at the lids.
// Both eyes use the same face-space axes so they reflect the same light.
function jade(x, y) {
  const r = Math.hypot(x, y);
  const white = [255, 249, 245];
  if (r > 1.01) return white;
  const angle = Math.atan2(y, x);
  const light = smoothstep(-y, -0.42, 0.91);
  const rays = Math.sin(41 * angle + 3 * r) + Math.sin(67 * angle - 5 * r);
  const grain = rays * bell((r - 0.67) / 0.21) * (0.2 + light);
  const arc = bell((r - 0.73) / 0.095) * smoothstep(-y, 0.16, 0.7);
  const iris = [
    12 + 28 * light + 47 * arc + 3 * grain,
    43 + 159 * light + 40 * arc + 9 * grain,
    58 + 108 * light + 18 * arc + 6 * grain,
  ];
  const rim = [24, 23 + 32 * light, 41 + 15 * light];
  const pupil = [12, 18 + 24 * light, 35 + 12 * light];
  const pupilEdge = smoothstep(Math.hypot(x / 0.41, y / 0.50), 0.94, 1.03);
  const ring = smoothstep(r, 0.83, 0.91);
  const edge = smoothstep(r, 0.987, 1.01);
  const key = Math.hypot(x + 0.41, (y - 0.34) * 1.24);
  const spark = Math.hypot(x + 0.12, (y - 0.53) * 1.24);
  const fill = Math.hypot(x - 0.47, (y + 0.45) * 1.24);
  const glint = Math.max(1 - smoothstep(key, 0.18, 0.205), 0.25 * bell(key / 0.31),
    1 - smoothstep(spark, 0.046, 0.063), 0.92 * (1 - smoothstep(fill, 0.082, 0.109)));
  return iris.map((value, i) => {
    const body = lerp(lerp(pupil[i], value, pupilEdge), rim[i], ring);
    return Math.min(255, Math.round(lerp(lerp(body, white[i], edge), 255, glint)));
  });
}

function eyePng() {
  const size = 512;
  const row = 1 + 3 * size;
  const pixels = Buffer.alloc(row * size); // PNG filter 0 on every row
  for (let j = 0; j < size; ++j) {
    for (let i = 0; i < size; ++i) {
      const x = (i + 0.5) / size - 0.5;
      const y = 0.5 - (j + 0.5) / size;
      pixels.set(jade(x / 0.285, y / 0.354), j * row + 1 + i * 3);
    }
  }
  function chunk(type, data) {
    const bytes = Buffer.alloc(12 + data.length);
    bytes.writeUInt32BE(data.length);
    bytes.write(type, 4);
    data.copy(bytes, 8);
    bytes.writeUInt32BE(crc32(bytes.subarray(4, -4)), bytes.length - 4);
    return bytes;
  }
  const header = Buffer.alloc(13);
  header.writeUInt32BE(size);
  header.writeUInt32BE(size, 4);
  header[8] = 8;
  header[9] = 2; // RGB
  return Buffer.concat([Buffer.from('89504e470d0a1a0a', 'hex'), chunk('IHDR', header),
    chunk('IDAT', deflateSync(pixels)), chunk('IEND', Buffer.alloc(0))]);
}

function rgb(count, paint) {
  const color = new T.BufferAttribute(new Float32Array(count * 3), 3);
  for (let i = 0; i < count; ++i) paint(i).toArray(color.array, i * 3);
  return color;
}

function skin({ position, ear }) {
  const base = new T.Color(0xffdbbe);
  const cheek = new T.Color(0xff997c);
  const shade = new T.Color(0xdc8f75);
  const tint = new T.Color();
  return rgb(position.count, i => {
    if (ear) {
      const bowl = bell(ear.getX(i) / 0.55) * bell(ear.getY(i) / 0.6);
      return tint.copy(base).lerp(shade, 0.13 + 0.6 * bowl * Math.max(0, ear.getZ(i)));
    }
    const x = Math.abs(position.getX(i)), y = position.getY(i);
    const front = smoothstep(position.getZ(i), 0.08, 0.26);
    const blush = bell((x - 0.218) / 0.085) * bell((y - 0.3) / 0.054);
    const nose = bell(x / 0.04) * bell((y - 0.28) / 0.028);
    return tint.copy(base).lerp(cheek, front * (0.42 * blush + 0.16 * nose))
      .lerp(shade, 0.23 * (1 - smoothstep(y, 0.015, 0.115)));
  });
}

function eyePaint(geometry, opening) {
  const { position } = geometry.attributes;
  const box = new T.Box3().setFromBufferAttribute(position);
  const center = box.getCenter(new T.Vector3());
  const span = (box.max.x - box.min.x) * 1.02;
  const uv = new T.BufferAttribute(new Float32Array(position.count * 2), 2);
  geometry.setAttribute('uv', uv);
  const tint = new T.Color();
  return rgb(position.count, i => {
    uv.setXY(i, 0.5 + (position.getX(i) - center.x) / span,
      0.5 - (position.getY(i) - center.y) / span);
    const shadow = smoothstep(opening.getX(i), 0.72, 1);
    return tint.setRGB(1 - 0.54 * shadow, 1 - 0.58 * shadow, 1 - 0.43 * shadow);
  });
}

function bake(mesh, layer) {
  mesh.updateWorldMatrix(true, false);
  const src = mesh.geometry.attributes;
  const geometry = new T.BufferGeometry();
  const position = src.position.clone().applyMatrix4(mesh.matrixWorld);
  geometry.setAttribute('position', position);
  let color;
  if (layer === 'Skin') {
    geometry.setAttribute('normal', src.normal.clone().applyNormalMatrix(
      new T.Matrix3().getNormalMatrix(mesh.matrixWorld)));
    color = skin(src);
  } else if (layer === 'Jade') {
    color = eyePaint(geometry, src.opening);
  } else if (layer === 'Ink') {
    const ink = mesh.material.color.clone().lerp(new T.Color(0x211c29), 0.4);
    color = rgb(position.count, () => ink);
  } else {
    // The moving mouth extends around the cheek for profile views. Bake just
    // the forward-facing stroke, retaining the feathered RGBA edges.
    color = src.color.clone();
    const width = mesh.material.uniforms.halfWidth.value;
    for (let i = 0; i < color.count; ++i) {
      const fade = smoothstep(Math.abs(position.getX(i)), width - 0.015, width + 0.002);
      color.setW(i, color.getW(i) * (1 - fade));
    }
  }
  geometry.setAttribute('color', color);

  // Reflect the ear in vertex space. Eye grids are already mirrored in their
  // coordinates. Reorient all painted triangles toward +Z and drop closed strips.
  const mirrored = mesh.matrixWorld.determinant() < 0;
  const indices = [], source = mesh.geometry.index.array;
  const a = new T.Vector3(), b = new T.Vector3(), c = new T.Vector3();
  for (let i = 0; i < source.length; i += 3) {
    const u = source[i], v = source[i + 1], w = source[i + 2];
    if (color.itemSize === 4 && !color.getW(u) && !color.getW(v) && !color.getW(w)) continue;
    a.fromBufferAttribute(position, u);
    b.fromBufferAttribute(position, v).sub(a);
    c.fromBufferAttribute(position, w).sub(a);
    const normal = b.cross(c);
    if (normal.lengthSq() < 1e-22) continue;
    const flip = layer === 'Skin' ? mirrored : normal.z < 0;
    indices.push(u, flip ? w : v, flip ? v : w);
  }
  geometry.setIndex(indices);
  if (layer === 'Skin') return geometry;
  const paint = mergeVertices(geometry, 1e-7);
  paint.computeVertexNormals();
  return paint;
}

// Small static glTF subset: one identity node, one mesh, one embedded PNG.
// No DOM, canvas, FileReader or runtime shader dependency.
function encode(layers) {
  const chunks = [], bufferViews = [], accessors = [], materials = [], primitives = [];
  let length = 0;
  function append(data, target) {
    const bytes = Buffer.from(data.buffer, data.byteOffset, data.byteLength);
    const view = { buffer: 0, byteOffset: length, byteLength: bytes.length, target };
    const padding = (4 - bytes.length % 4) % 4;
    chunks.push(bytes, Buffer.alloc(padding));
    length += bytes.length + padding;
    return bufferViews.push(view) - 1;
  }
  function accessor(attr, bounds) {
    const index = attr.itemSize === 1;
    const componentType = index ? (attr.array instanceof Uint16Array ? 5123 : 5125) : 5126;
    assert(index || (attr.array instanceof Float32Array && attr.array.every(Number.isFinite)));
    const bufferView = append(attr.array, index ? 34963 : 34962);
    return accessors.push({
      bufferView, componentType, count: attr.count, type: index ? 'SCALAR' : `VEC${attr.itemSize}`,
      min: bounds?.min.toArray(), max: bounds?.max.toArray(),
    }) - 1;
  }
  const bounds = new T.Box3();
  for (const [name, parts] of Object.entries(layers)) {
    const geometry = mergeGeometries(parts.map(part => bake(part, name)));
    geometry.computeBoundingBox();
    bounds.union(geometry.boundingBox);
    const { position, normal, color, uv } = geometry.attributes;
    const attributes = {
      POSITION: accessor(position, geometry.boundingBox), NORMAL: accessor(normal), COLOR_0: accessor(color),
    };
    if (uv) attributes.TEXCOORD_0 = accessor(uv);
    const pbrMetallicRoughness = { metallicFactor: 0, roughnessFactor: 0.88 };
    if (uv) pbrMetallicRoughness.baseColorTexture = { index: 0 };
    const material = { name, pbrMetallicRoughness };
    if (name !== 'Skin') material.extensions = { KHR_materials_unlit: {} };
    if (name === 'Expression') material.alphaMode = 'BLEND';
    primitives.push({ attributes, indices: accessor(geometry.index), material: materials.push(material) - 1 });
  }
  assert(bounds.min.y === 0 && bounds.max.y === 1, 'Expected unit chin-to-crown height');
  const image = append(eyePng());
  const json = Buffer.from(JSON.stringify({
    asset: { version: '2.0', generator: 'humanoit_portrait.mjs' },
    scene: 0, scenes: [{ nodes: [0] }], nodes: [{ name: 'HumanoitPortrait', mesh: 0 }],
    meshes: [{ name: 'Portrait', primitives }], materials, extensionsUsed: ['KHR_materials_unlit'],
    images: [{ name: 'Jade', mimeType: 'image/png', bufferView: image }],
    textures: [{ sampler: 0, source: 0 }], samplers: [{ wrapS: 33071, wrapT: 33071, minFilter: 9987, magFilter: 9729 }],
    buffers: [{ byteLength: length }], bufferViews, accessors,
  }));
  const pad = Buffer.alloc((4 - json.length % 4) % 4, 0x20);
  const size = json.length + pad.length;
  const header = Buffer.alloc(20);
  header.write('glTF');
  header.writeUInt32LE(2, 4);
  header.writeUInt32LE(28 + size + length, 8);
  header.writeUInt32LE(size, 12);
  header.write('JSON', 16);
  const bin = Buffer.alloc(8);
  bin.writeUInt32LE(length);
  bin.write('BIN', 4);
  return Buffer.concat([header, json, pad, bin, ...chunks]);
}

export function buildPortrait() {
  const face = createAnimeSurface(new T.MeshStandardMaterial());
  const eyes = createAnimeEyes(face.depth);
  const mouth = createAnimeMouth(face.depth);
  const pose = { smile: 0.1 };
  for (const part of [face, eyes, mouth]) part.update(pose);
  const lids = eyes.group.children;
  const irises = lids.filter(m => m.geometry.hasAttribute('opening'));
  assert.equal(irises.length, 2, 'Expected two curved eye apertures');
  return encode({
    Skin: face.group.children,
    Jade: irises,
    Ink: lids.filter(m => !irises.includes(m)),
    Expression: mouth.group.children,
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const path = join(homedir(), 'Documents/games/character/humanoit-portrait.glb');
  const glb = buildPortrait();
  await mkdir(dirname(path), { recursive: true });
  await writeFile(path, glb, { flag: 'wx', mode: 0o600 });
  console.log(`${path} (${glb.length} bytes)`);
}
