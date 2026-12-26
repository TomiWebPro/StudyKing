// The tracer of `tracer.dart` for a graphics card. It follows that one line by
// line; what is said there about why is not said again. `gpu.dart` packs the
// scenes and says what is where.

typedef __global const float* Floats;
typedef __global const int* Ints;

#define ROOM_X 1.25f
#define SILL 1.05f
#define SPRING 2.2f
#define ARCH 0.72f
#define DEEP 0.2f
#define INST 40
#define PART 16
#define LOOK 56
#define LAMPS 8
#define NONE -1
#define WALL -2
#define FLOOR -3
#define GLASS -4

typedef struct {
  Floats inst, looks, rects, glasses, parts, planes, depths;
  Ints moments, faces;
  __global const ushort8 *tex;
  __global const uchar4 *atlas, *glow;
  int still;  // How many shapes belong to the room.
  // The moment that is looked at.
  Floats look, rect, glass, own;
  int count, lamps, panes;
} Scene;

typedef struct { float t; float3 n, l; int face, id; } Hit;
typedef struct { float3 c, e; float rough, spec, metal; } Surf;

// ---------------------------------------------------------------- numbers

static float rnd(uint *s) {
  uint x = *s;
  x ^= x << 13;
  x ^= x >> 17;
  x ^= x << 5;
  *s = x;
  return (x & 0xFFFFFF) * (1.0f / 16777216.0f);
}

static uint mixed(uint x) {
  x = (x ^ (x >> 16)) * 0x7feb352dU;
  x = (x ^ (x >> 15)) * 0x846ca68bU;
  return x ^ (x >> 16);
}

static float hashed(long h) {
  h = (h ^ (h >> 13)) * 1274126177L;
  h = h ^ (h >> 16);
  return (float)(int)(h & 0xFFFF) * (1.0f / 65535.0f);
}

static long along_z(int z) {
  long m = ((long)z * 2147483647L) % 1000003L;
  return m < 0 ? m + 1000003L : m;
}

static float noise(float x, float y, float z) {
  float fx = floor(x), fy = floor(y), fz = floor(z);
  const long A = 374761393L, B = 668265263L;
  long h = (long)(int)fx * A + (long)(int)fy * B;
  long n = h + along_z((int)fz), f = h + along_z((int)fz + 1);
  fx = x - fx; fy = y - fy; fz = z - fz;
  fx = fx * fx * (3 - 2 * fx);
  fy = fy * fy * (3 - 2 * fy);
  fz = fz * fz * (3 - 2 * fz);
  return mix(mix(mix(hashed(n), hashed(n + A), fx),
                 mix(hashed(n + B), hashed(n + A + B), fx), fy),
             mix(mix(hashed(f), hashed(f + A), fx),
                 mix(hashed(f + B), hashed(f + A + B), fx), fy), fz);
}

static float fbm(float x, float y, float z) {
  return noise(x, y, z) * 0.55f + noise(x * 2.1f, y * 2.1f, z * 2.1f) * 0.28f +
         noise(x * 4.3f, y * 4.3f, z * 4.3f) * 0.17f;
}

static float smooth(float a, float b, float x) {
  float t = clamp((x - a) / (b - a), 0.0f, 1.0f);
  return t * t * (3 - 2 * t);
}

static float edge_of(float half_) { return min(0.010f, half_ * 0.4f); }

// ---------------------------------------------------------------- surfaces

// What is known by a distance only: the hourglass, which is 1.16 times as
// large as it was drawn.
#define DRAWN 1.16f

static float glass_at(float y) {
  float v = clamp(fabs(y) / 0.44f, 0.0f, 1.0f);
  float swell = powr(sin(v * M_PI_F * 0.5f), 0.8f);
  float c = (v - 0.82f) / 0.2f;
  float close = v > 0.82f ? sqrt(max(0.0f, 1 - c * c)) : 1.0f;
  return 0.020f + (GLASS_RADIUS - 0.05f) * swell * (0.55f + 0.45f * close);
}

static float field(int which, float3 p) {
  p /= DRAWN;
  float q = sqrt(p.x * p.x + p.z * p.z);
  if (which == 6)
    return max((q - glass_at(p.y)) * 0.62f, fabs(p.y) - 0.44f) * DRAWN;
  float inside = (q - (glass_at(p.y) - 0.012f)) * 0.62f;
  if (which == 4) {
    float level = p.y - (0.17f + 0.32f * q);
    return max(max(inside, level * 0.9f), -p.y) * DRAWN;
  }
  float ripple = 0.0022f * sin(q * 70) +
                 0.010f * (fbm(p.x * 16, 2, p.z * 16) - 0.5f);
  float slope = p.y - (-0.215f - 0.62f * q + ripple);
  return max(max(inside, slope * 0.8f), -0.43f - p.y) * DRAWN;
}

// How far a point is outside a part that fills the cube from -1 to 1.
static float unit_at(const Scene *S, int part, float3 p) {
  Floats P = S->parts + part * PART;
  int kind = (int)P[7];
  float3 a = fabs(p);
  if (kind == 0) return max(a.x, max(a.y, a.z)) - 1;
  if (kind == 1)
    return max((sqrt(p.x * p.x + p.z * p.z) - P[8] -
                (P[9] - P[8]) * (p.y + 1) * 0.5f) * 0.8f, a.y - 1);
  if (kind == 2) return length(p) - 1;
  float3 q = p * (float3)(P[1], P[2], P[3]) + (float3)(P[4], P[5], P[6]);
  if (kind == 3) {
    float d = -1e30f;
    Floats N = S->planes + (int)P[11] * 4;
    int n = (int)P[12];
    for (int i = 0; i < n; i++, N += 4)
      d = max(d, N[0] * q.x + N[1] * q.y + N[2] * q.z - N[3]);
    return d / P[10];
  }
  return field(kind, q) / P[10];
}

static float3 turn(Floats m, float3 v) {
  return (float3)(m[0] * v.x + m[1] * v.y + m[2] * v.z,
                  m[3] * v.x + m[4] * v.y + m[5] * v.z,
                  m[6] * v.x + m[7] * v.y + m[8] * v.z);
}

static float3 back(Floats m, float3 v) {
  return (float3)(m[0] * v.x + m[3] * v.y + m[6] * v.z,
                  m[1] * v.x + m[4] * v.y + m[7] * v.z,
                  m[2] * v.x + m[5] * v.y + m[8] * v.z);
}

static float blend_at(const Scene *S, Floats I, float3 p) {
  float a = unit_at(S, (int)I[21], p);
  float s = I[23];
  if (s <= 0) return a;
  return a + (unit_at(S, (int)I[22], turn(I + 27, p)) - a) * s;
}

// ---------------------------------------------------------------- hits

static bool put(Hit *h, int id, float t, float3 l, float3 n, int face) {
  h->t = t;
  h->l = l;
  h->n = n;
  h->face = face;
  h->id = id;
  return true;
}

static bool hit_box(Floats I, int id, float3 o, float3 d, Hit *h, bool shadow) {
  float3 e = (float3)(I[14], I[15], I[16]);
  d = select(d, copysign((float3)(1e-9f), d), fabs(d) < 1e-9f);
  float3 a = (-e - o) / d, b = (e - o) / d;
  float3 lo = min(a, b), hi = max(a, b);
  float tn = max(lo.x, max(lo.y, lo.z)), tf = min(hi.x, min(hi.y, hi.z));
  if (tn > tf) return false;
  bool inside = tn < 1e-5f;
  float t = inside ? tf : tn;
  if (t < 1e-5f || t >= h->t) return false;
  if (shadow) return true;
  float3 k = inside ? hi : lo;
  int ax = k.x == t ? 0 : k.y == t ? 1 : 2;
  float3 p = o + d * t;
  float s = (ax == 0 ? d.x : ax == 1 ? d.y : d.z) > 0 ? -1.0f : 1.0f;
  float out = inside ? -s : s;
  float3 n = (float3)(ax == 0 ? s : 0, ax == 1 ? s : 0, ax == 2 ? s : 0);
  if (!inside && I[17] == 0) {
    float r = edge_of(min(e.x, min(e.y, e.z)));
    float3 q = (r - e + fabs(p)) / r;
    if (ax != 0 && q.x > 0) n.x = sign(p.x) * q.x;
    if (ax != 1 && q.y > 0) n.y = sign(p.y) * q.y;
    if (ax != 2 && q.z > 0) n.z = sign(p.z) * q.z;
    n = normalize(n);
  }
  return put(h, id, t, p, n, ax * 2 + (out > 0 ? 0 : 1));
}

static bool hit_turned(Floats I, int id, float3 o, float3 d, Hit *h,
                       bool shadow) {
  float h2 = I[14], r0 = I[15], r1 = I[16];
  float k = (r1 - r0) / (2 * h2), m = (r0 + r1) / 2, ro = m + k * o.y;
  float a = d.x * d.x + d.z * d.z - k * k * d.y * d.y;
  float b = o.x * d.x + o.z * d.z - k * d.y * ro;
  float c = o.x * o.x + o.z * o.z - ro * ro;
  float disc = b * b - a * c;
  bool any = false;
  if (disc > 0 && fabs(a) > 1e-9f) {
    float q = sqrt(disc);
    for (int i = 0; i < 2; i++) {
      float t = (-b + (i == 0 ? -q : q)) / a;
      if (t < 1e-5f || t >= h->t) continue;
      float3 p = o + d * t;
      if (fabs(p.y) > h2 || m + k * p.y < 0) continue;
      float l = sqrt(p.x * p.x + p.z * p.z);
      if (l < 1e-9f) continue;
      if (shadow) return true;
      float3 n = (float3)(p.x / l, -k, p.z / l);
      float e = edge_of(min(h2, max(r0, r1)));
      float over = (e - h2 + fabs(p.y)) / e;
      if (over > 0) n.y += sign(p.y) * over;
      n = normalize(n);
      if (dot(n, d) > 0) n = -n;
      any = put(h, id, t, p, n, 0);
    }
  }
  if (fabs(d.y) > 1e-9f) {
    for (int i = 0; i < 2; i++) {
      float cap = i == 0 ? h2 : -h2, r = i == 0 ? r1 : r0;
      if (r <= 0) continue;
      float t = (cap - o.y) / d.y;
      if (t < 1e-5f || t >= h->t) continue;
      float3 p = o + d * t;
      float q = sqrt(p.x * p.x + p.z * p.z);
      if (q > r) continue;
      if (shadow) return true;
      float e = edge_of(min(h2, r)), over = max(0.0f, (e - r + q) / e);
      float w = max(q, 1e-9f);
      float3 n = normalize((float3)(p.x * over / w, d.y > 0 ? -1.0f : 1.0f,
                                    p.z * over / w));
      p.y = cap;
      any = put(h, id, t, p, n, i + 1);
    }
  }
  return any;
}

static bool hit_ball(Floats I, int id, float3 o, float3 d, Hit *h,
                     bool shadow) {
  float r = I[14], b = dot(o, d), disc = b * b - dot(o, o) + r * r;
  if (disc < 0) return false;
  float q = sqrt(disc), t = -b - q, s = 1;
  if (t < 1e-5f) {
    t = -b + q;
    s = -1;
  }
  if (t < 1e-5f || t >= h->t) return false;
  if (shadow) return true;
  float3 p = o + d * t;
  return put(h, id, t, p, p * (s / r), 0);
}

static bool hit_convex(const Scene *S, Floats I, int id, float3 o, float3 d,
                       Hit *h, bool shadow) {
  Floats P = S->parts + (int)I[21] * PART, N = S->planes + (int)P[11] * 4;
  int count = (int)P[12], face = 0, last = 0;
  float tn = -1e30f, tf = 1e30f;
  for (int i = 0; i < count; i++) {
    float3 n = (float3)(N[i * 4], N[i * 4 + 1], N[i * 4 + 2]);
    float dn = dot(n, d), on = N[i * 4 + 3] - dot(n, o);
    if (fabs(dn) < 1e-9f) {
      if (on < 0) return false;
      continue;
    }
    float t = on / dn;
    if (dn < 0) {
      if (t > tn) { tn = t; face = i; }
    } else if (t < tf) {
      tf = t;
      last = i;
    }
    if (tn > tf) return false;
  }
  float t = tn, s = 1;
  int f = face;
  if (t < 1e-5f) {
    t = tf;
    f = last;
    s = -1;
  }
  if (t < 1e-5f || t >= h->t) return false;
  if (shadow) return true;
  float3 p = o + d * t;
  float3 a = (float3)(N[f * 4], N[f * 4 + 1], N[f * 4 + 2]), n = a;
  float e = edge_of(I[4] * 0.1f);
  for (int i = 0; i < count; i++) {
    if (i == f) continue;
    float3 b = (float3)(N[i * 4], N[i * 4 + 1], N[i * 4 + 2]);
    float q = N[i * 4 + 3] - dot(b, p);
    if (q >= e || dot(a, b) > 0.95f) continue;
    n += b * (1 - q / e);
  }
  return put(h, id, t, p, normalize(n) * s, f);
}

static float field_to(int which, float3 p, float top) {
  float d = field(which, p);
  return top < 1e8f ? max(d, p.y - top) : d;
}

static bool hit_field(int which, float radius, float top, int id, float3 o,
                      float3 d, Hit *h, bool shadow) {
  float b = dot(o, d), c = dot(o, o) - radius * radius;
  float q = sqrt(max(0.0f, b * b - c));
  float t = max(1e-4f, -b - q), end = min(h->t, -b + q);
  float s = field_to(which, o + d * t, top) < 0 ? -1.0f : 1.0f;
  for (int i = 0; i < 120 && t < end; i++) {
    float3 p = o + d * t;
    float v = field_to(which, p, top) * s;
    if (v < 4e-4f && t > 2e-3f) {
      if (shadow) return true;
      float e = which == 6 ? 6e-3f : 6e-4f;
      float3 x = (float3)(e, 0, 0), y = x.yxz, z = x.yzx;
      float3 n = (float3)(
          field_to(which, p + x, top) - field_to(which, p - x, top),
          field_to(which, p + y, top) - field_to(which, p - y, top),
          field_to(which, p + z, top) - field_to(which, p - z, top));
      return put(h, id, t, p, n / (length(n) + 1e-12f) * s, 0);
    }
    t += max(v * 0.85f, 3e-4f);
  }
  return false;
}

static bool hit_blend(const Scene *S, Floats I, int id, float3 o, float3 d,
                      Hit *h, bool shadow) {
  float3 e = (float3)(I[14], I[15], I[16]), u = o / e, v = d / e;
  float3 w = select(v, copysign((float3)(1e-9f), v), fabs(v) < 1e-9f);
  float3 a = (-1.01f - u) / w, b = (1.01f - u) / w;
  float3 lo = min(a, b), hi = max(a, b);
  float tn = max(lo.x, max(lo.y, lo.z)), tf = min(h->t, min(hi.x, min(hi.y, hi.z)));
  bool enters = tn > 1e-4f;
  if (!enters) tn = 1e-4f;
  if (tn > tf) return false;
  float t = tn, first = blend_at(S, I, u + v * t);
  if (enters && first < 0) {
    if (shadow) return true;
    int side = lo.x == tn ? 0 : lo.y == tn ? 1 : 2;
    float3 n = (float3)(side == 0 ? (v.x > 0 ? -1 : 1) : 0,
                        side == 1 ? (v.y > 0 ? -1 : 1) : 0,
                        side == 2 ? (v.z > 0 ? -1 : 1) : 0);
    return put(h, id, t, o + d * t, n, -1);
  }
  float s = first < 0 ? -1.0f : 1.0f, speed = length(v);
  for (int i = 0; i < 90 && t < tf; i++) {
    float3 p = u + v * t;
    float q = (i == 0 ? first : blend_at(S, I, p)) * s;
    if (q < 1.5e-3f && t > 2e-3f) {
      if (shadow) return true;
      float3 r = max((float3)(2e-3f),
                     min(0.010f, 0.4f * min(e.x, min(e.y, e.z))) / e);
      float3 x = (float3)(r.x, 0, 0), y = (float3)(0, r.y, 0),
             z = (float3)(0, 0, r.z);
      float3 n = (float3)(blend_at(S, I, p + x) - blend_at(S, I, p - x),
                          blend_at(S, I, p + y) - blend_at(S, I, p - y),
                          blend_at(S, I, p + z) - blend_at(S, I, p - z)) /
                 (r * e);
      return put(h, id, t, p * e, n / (length(n) + 1e-12f) * s, -1);
    }
    t += max(q * 0.9f, 2e-3f) / speed;
  }
  return false;
}

static bool in_arch(float x, float y) {
  float dx = x - ROOM_X;
  if (fabs(dx) >= ARCH || y <= SILL) return false;
  if (y < SPRING) return true;
  float dy = y - SPRING;
  return dx * dx + dy * dy < ARCH * ARCH;
}

static bool hit_wall(float3 o, float3 d, Hit *h, bool shadow) {
  if (fabs(d.z) < 1e-9f) return false;
  float ta = 0;
  if (o.z > 0) {
    if (d.z > 0) return false;
    ta = -o.z / d.z;
    float x = o.x + d.x * ta, y = o.y + d.y * ta;
    if (!in_arch(x, y)) {
      if (ta < h->t && ta > 1e-5f) {
        if (shadow) return true;
        return put(h, WALL, ta, (float3)(x, y, 0), (float3)(0, 0, 1), 0);
      }
      return false;
    }
  } else if (o.z < -DEEP) {
    return false;
  }
  float tb = d.z < 0 ? (-DEEP - o.z) / d.z : -o.z / d.z;
  if (in_arch(o.x + d.x * tb, o.y + d.y * tb)) return false;
  if (shadow && ta >= 1e-5f && tb < h->t) return true;
  float lo = ta, hi = tb;
  for (int i = 0; i < 20; i++) {
    float m = (lo + hi) / 2;
    if (in_arch(o.x + d.x * m, o.y + d.y * m)) lo = m;
    else hi = m;
  }
  if (lo >= h->t || lo < 1e-5f) return false;
  if (shadow) return true;
  float3 p = o + d * lo, n = (float3)(0, 0, 0);
  if (p.y > SPRING) n = normalize((float3)(ROOM_X - p.x, SPRING - p.y, 0));
  else if (p.y - SILL < 1e-4f) n.y = 1;
  else n.x = p.x > ROOM_X ? -1 : 1;
  return put(h, WALL, lo, p, n, 1);
}

static bool hit_floor(float3 o, float3 d, Hit *h, bool shadow) {
  if (d.y > -1e-9f || o.y <= 0) return false;
  float t = -o.y / d.y;
  if (t >= h->t || t < 1e-5f) return false;
  float z = o.z + d.z * t;
  if (z < 0) return false;
  if (shadow) return true;
  return put(h, FLOOR, t, (float3)(o.x + d.x * t, 0, z), (float3)(0, 1, 0), 0);
}

static bool misses(float3 p, float3 d, float r) {
  float b = dot(p, d), c = dot(p, p) - r * r;
  return (c > 0 && b > 0) || b * b - c < 0;
}

static bool hit_placed(const Scene *S, Floats I, int id, float3 o, float3 d,
                       Hit *h, bool shadow) {
  float3 p = o - (float3)(I[1], I[2], I[3]);
  if (misses(p, d, I[4])) return false;
  if (shadow && I[18] == 0) return false;
  float3 q = turn(I + 5, p), e = turn(I + 5, d);
  bool hit;
  switch ((int)I[0]) {
    case 0: hit = hit_box(I, id, q, e, h, shadow); break;
    case 1: hit = hit_turned(I, id, q, e, h, shadow); break;
    case 2: hit = hit_ball(I, id, q, e, h, shadow); break;
    case 3: hit = hit_convex(S, I, id, q, e, h, shadow); break;
    case 4: hit = hit_field((int)I[14], I[4], 1e9f, id, q, e, h, shadow); break;
    default: hit = hit_blend(S, I, id, q, e, h, shadow);
  }
  if (hit && !shadow) h->n = back(I + 5, h->n);
  return hit;
}

// The nearest thing, or for a shadow anything at all.
static bool trace(const Scene *S, float3 o, float3 d, Hit *h, bool shadow) {
  h->id = NONE;
  if (hit_wall(o, d, h, shadow) && shadow) return true;
  if (hit_floor(o, d, h, shadow) && shadow) return true;
  // Two boards along the floor, the window, and the plinth.
  int from = d.y >= 0 && o.y > 0.2f ? 2 : 0;
  if (misses(o - (float3)(ROOM_X, (SILL + SPRING + ARCH) / 2, -0.05f), d, 1.22f)) {
    for (; from < 2; from++)
      if (hit_placed(S, S->inst + from * INST, from, o, d, h, shadow) && shadow)
        return true;
    from = S->still - 1;
  }
  for (; from < S->still; from++)
    if (hit_placed(S, S->inst + from * INST, from, o, d, h, shadow) && shadow)
      return true;
  Floats L = S->look;
  if (!misses(o - (float3)(L[47], L[48], L[49]), d, L[50])) {
    for (int i = 0; i < S->count; i++)
      if (hit_placed(S, S->own + i * INST, S->still + i, o, d, h, shadow) &&
          shadow)
        return true;
  }
  if (shadow) return false;
  for (int i = 0; i < S->panes; i++) {
    Floats G = S->glass + i * 5;
    float3 p = o - (float3)(G[0], G[1], G[2]);
    if (!misses(p, d, G[3]))
      hit_field(6, G[3], G[4], GLASS, p, d, h, false);
  }
  return h->id != NONE;
}

static bool blocked(const Scene *S, float3 o, float3 d, float most) {
  Hit h;
  h.t = most;
  return trace(S, o, d, &h, true);
}

// ---------------------------------------------------------------- textures

static void look_up(const Scene *S, int face, float a, float b, Surf *s) {
  Ints F = S->faces + face * 3;
  int w = F[1], h = F[2];
  a = clamp(a, 0.0f, w - 1.001f);
  b = clamp(b, 0.0f, h - 1.001f);
  int i = (int)a, j = (int)b;
  float x = a - i, y = b - j;
  __global const ushort8 *p = S->tex + F[0] + j * w + i;
  float8 c = mix(mix(convert_float8(p[0]), convert_float8(p[1]), x),
                 mix(convert_float8(p[w]), convert_float8(p[w + 1]), x), y);
  s->c = c.s012 * (1 / 32768.0f);
  s->rough = c.s3 * (1 / 32768.0f);
  s->e = c.s456 * (1 / 4096.0f);
  s->metal = c.s7 * (1 / 65535.0f);
}

// Part [part] at a point of the cube from -1 to 1.
static void paint(const Scene *S, int part, float3 p, int face, Surf *s) {
  Floats P = S->parts + part * PART;
  int kind = (int)P[0];
  float a, b;
  float3 q = fabs(p);
  if (kind == 1) {
    if (face < 0) {
      face = 0;
      if (q.y > 0.995f) {
        float r = p.y > 0 ? P[9] : P[8], in = r * 0.985f;
        if (p.x * p.x + p.z * p.z < in * in) face = p.y > 0 ? 1 : 2;
      }
    }
    if (face == 0) {
      a = atan2pi(p.x, p.z);
      b = p.y;
    } else {
      a = p.x;
      b = p.z;
    }
  } else {
    int axis = face >= 0 && kind == 0 ? face / 2
               : q.x > q.y && q.x > q.z ? 0 : q.y > q.z ? 1 : 2;
    float on = axis == 0 ? p.x : axis == 1 ? p.y : p.z;
    if (face < 0 || kind != 0) face = axis * 2 + (on > 0 ? 0 : 1);
    a = axis == 0 ? p.z : p.x;
    b = axis == 1 ? p.z : p.y;
    if (kind == 2) {
      float k = 1 / max(fabs(on), 1e-6f);
      a *= k;
      b *= k;
    } else {
      a *= axis == 0 ? 1.0f : P[14];
    }
  }
  Ints F = S->faces + (4 + part * 6 + face) * 3;
  look_up(S, 4 + part * 6 + face, (a + 1) * 0.5f * (F[1] - 1),
          (b + 1) * 0.5f * (F[2] - 1), s);
  s->spec = P[13];
}

static float ease(float t) {
  t = clamp(t, 0.0f, 1.0f);
  return t * t * t * (t * (t * 6 - 15) + 10);
}

static void surface(const Scene *S, int id, float3 l, int face, Surf *s) {
  if (id == WALL) {
    float a = (l.x + 1.70f) * 1000, b = (l.y + 0.01f) * 1000;
    if (a >= 0 && b >= 0 && a < S->faces[1] - 1 && b < S->faces[2] - 1)
      look_up(S, 0, a, b, s);
    else
      look_up(S, 1, (l.x + 7) * 125, l.y * 125, s);
    s->spec = 0.03f;
    return;
  }
  if (id == FLOOR) {
    float a = (l.x + 2.6f) * 500, b = l.z * 500;
    if (a >= 0 && a < S->faces[7] - 1 && b < S->faces[8] - 1)
      look_up(S, 2, a, b, s);
    else
      look_up(S, 3, (l.x + 7) * 125, l.z * 125, s);
    s->spec = 0.04f;
    return;
  }
  Floats I = S->inst + id * INST;
  if (id >= S->still) I = S->own + (id - S->still) * INST;
  int mode = (int)I[20];
  if (mode == 2) {
    // The light on its way.
    float u = fabs(l.x) / I[14], v = fabs(l.y) / I[15];
    bool bar = u < 0.07f || v < 0.06f || u > 0.86f || v > 0.86f;
    s->c = (float3)(0.15f, 0.10f, 0.07f);
    s->e = !bar && face >= 4 ? (float3)(I[24], I[25], I[26]) : (float3)(0, 0, 0);
    s->rough = 0.8f;
    s->spec = 0.04f;
    s->metal = 0;
    return;
  }
  int a = (int)I[21], b = (int)I[22];
  if (mode == 0) {
    Floats P = S->parts + a * PART;
    paint(S, a, (l - (float3)(P[4], P[5], P[6])) / (float3)(P[1], P[2], P[3]),
          face, s);
    return;
  }
  float3 u = l / (float3)(I[36], I[37], I[38]);
  float n = 0.8f * (u.x + 1) / 2 +
            0.2f * noise(l.x * 40 + I[26], l.y * 40, l.z * 40);
  float k = ease((I[23] - 0.14f - 0.42f * n) / 0.26f);
  Surf t;
  if (k < 1) {
    paint(S, a, u, -1, s);
    s->e *= I[24];
  }
  if (k > 0) {
    paint(S, b, turn(I + 27, u), -1, &t);
    t.e *= I[25];
    if (k >= 1) {
      *s = t;
    } else {
      s->c = mix(s->c, t.c, k);
      s->e = mix(s->e, t.e, k);
      s->rough = mix(s->rough, t.rough, k);
      s->spec = mix(s->spec, t.spec, k);
      s->metal = mix(s->metal, t.metal, k);
    }
  }
}

static float relief_of(const Scene *S, int id) {
  if (id == WALL) return 0.0035f;
  if (id == FLOOR) return 0.0016f;
  if (id >= S->still) return S->own[(id - S->still) * INST + 19];
  return S->inst[id * INST + 19];
}

// ---------------------------------------------------------------- the town

static float4 read(const Scene *S, int cell, float u, float b, bool clear) {
  int w = clear ? 720 : 180, h = clear ? 768 : 192;
  float x = clamp(clamp((u / 1.5f + 1) / 2, 0.0f, 1.0f) * w - 0.5f, 0.0f, w - 1.001f);
  float y = clamp(clamp((2.9f - b) / 3.2f, 0.0f, 1.0f) * h - 0.5f, 0.0f, h - 1.001f);
  int i = (int)x, j = (int)y, row = w * 3;
  float fx = x - i, fy = y - j;
  __global const uchar4 *p = (clear ? S->atlas : S->glow) +
                             (cell / 3 * h + j) * row + cell % 3 * w + i;
  float3 sum = (float3)(0, 0, 0);
  float all = 0;
  for (int n = 0; n < 4; n++) {
    float4 c = convert_float4(p[(n & 1) + (n >> 1) * row]) / 255.0f;
    float a = c.w * ((n & 1) ? fx : 1 - fx) * ((n >> 1) ? fy : 1 - fy);
    sum += c.xyz * a;
    all += a;
  }
  return (float4)(all > 0 ? sum / all : sum, all);
}

static float3 outside(const Scene *S, float x, float y) {
  Floats L = S->look;
  float3 low = vload3(0, L + 27), mid = vload3(0, L + 30), top = vload3(0, L + 33);
  float3 shade = vload3(0, L + 36), beam = vload3(0, L + 39), warm = vload3(0, L + 42);
  float b = (y - SILL) / ARCH / 2.6f, u = (x - ROOM_X) / ARCH;
  float4 cloud = read(S, 5, u, b * 2.6f, true);
  float m = smooth(0.1f, 0.52f, b), t = smooth(0.45f, 1.02f, b);
  float lo = smooth(0.36f, 0.66f, cloud.x) * L[46];
  float hi = smooth(0.4f, 0.72f, cloud.y) * L[46];
  float3 sky = low + (mid - low) * m, c = sky + (top - sky) * t;
  c += (low * 0.86f - c) * hi * 0.5f * (1 - 0.4f * t);
  c += (top * 1.15f - c) * lo * 0.42f * (1 - m * 0.3f);
  c += L[45] * cloud.z * t * (1 - lo) * (1 - hi);
  float py = (y - SILL) / ARCH;
  for (int d = 0; d < 5; d++) {
    float haze = S->depths[d];
    float4 p = read(S, d, u, py, true);
    float3 v = p.xyz * p.xyz * 1.6f;
    float4 g = read(S, d, u, py, false);
    g = g * g * 1.6f;
    float fog = haze + (1 - haze) * (1 - smooth(-0.1f, 0.75f, py)) *
                           (0.12f + haze * 0.7f);
    float3 lit = v.x * shade + v.z * beam + v.y * warm;
    float3 own = lit + (low * 0.8f - lit) * fog * (1 - 0.6f * min(1.0f, v.y));
    c += (own - c) * p.w;
    c += (g.x * 0.1f + g.y * (0.2f + haze * 0.5f)) * warm;
  }
  return c;
}

// ---------------------------------------------------------------- light

typedef struct {
  float3 light, glint;
  float3 v, f;  // The way to the eye and the colour of what is thrown back.
  float3 g;     // The geometry under the grain.
  float dull;
  float starts[12];
  int count;
  uint rng;
} Ray;

static float gleam(float3 v, float3 n, float3 l, float dull, float *white) {
  float3 h = l + v;
  h /= length(h) + 1e-9f;
  float nh = dot(n, h);
  *white = 0;
  if (nh <= 0) return 0;
  float lh = max(0.0f, dot(l, h)), a = dull * dull, a2 = a * a;
  float d = nh * nh * (a2 - 1) + 1, w = 1 - lh, w2 = w * w;
  *white = w2 * w2 * w;
  return min(24.0f, a2 / (d * d) / (4 * max(0.1f, lh * lh) * (dull + 0.5f)));
}

static float catches(const Ray *R, float3 n, float3 d) {
  float c = dot(n, d);
  if (R->dull <= 0) return c;
  float flat_ = dot(R->g, d);
  return flat_ <= 0 ? 0 : flat_ + (c - flat_) * min(1.0f, flat_ * 1.8f);
}

static void add(Ray *R, float3 c, float3 n, float3 k, float3 d, float least) {
  if (R->dull <= 0) {
    R->light += c * k;
    return;
  }
  float w, s = gleam(R->v, n, d, max(R->dull, least), &w);
  R->light += (c + s * (R->f + (1 - R->f) * w)) * k;
}

static float2 even(const Ray *R, int which) {
  int k = which * 2 + (R->dull > 0 ? 0 : 6);
  float a = R->starts[k] + fmod(R->count * 0.7548776662f, 1.0f);
  float b = R->starts[k + 1] + fmod(R->count * 0.5698402910f, 1.0f);
  return (float2)(a - floor(a), b - floor(b));
}

static void direct(const Scene *S, Ray *R, float3 x, float3 n, float3 c) {
  Floats L = S->look;
  float3 p = x + n * 2e-3f;
  float3 sun = vload3(0, L + 3);
  if (sun.x + sun.z > 0) {
    float2 e = even(R, 0);
    float3 way = vload3(0, L);
    float3 d = way + (float3)(e.x - 0.5f, e.y - 0.5f, rnd(&R->rng) - 0.5f) * L[6];
    float k = catches(R, n, d);
    if (k > 0 && !blocked(S, p, d, 1e29f)) add(R, c, n, sun * k, way, 0.3f);
  }
  {
    float2 e = even(R, 1);
    const float tall = SPRING + ARCH - SILL;
    float wx = ROOM_X + (e.x * 2 - 1) * ARCH, wy = SILL + e.y * tall;
    if (in_arch(wx, wy)) {
      float3 d = (float3)(wx, wy, -DEEP - 0.01f) - p;
      float d2 = dot(d, d), l = sqrt(d2);
      d /= l;
      float k = catches(R, n, d);
      if (k > 0 && d.z < 0 && !blocked(S, p, d, l - 1e-3f)) {
        k *= -d.z * (2 * ARCH * tall) / (max(d2, 0.35f) * M_PI_F);
        add(R, c, n, vload3(0, L + 7) * k, d, 0.5f);
      }
    }
  }
  float3 spot = vload3(0, L + 19);
  if (spot.x > 0) {
    float2 e = even(R, 2);
    float3 d = vload3(0, L + 13) +
               (float3)((e.x - 0.5f) * L[25], (e.y - 0.5f) * L[25],
                        (rnd(&R->rng) - 0.5f) * 0.22f) - p;
    float d2 = dot(d, d), l = sqrt(d2);
    d /= l;
    float k = catches(R, n, d);
    if (k > 0) {
      float f = (-dot(d, vload3(0, L + 16)) - L[22]) / L[23];
      if (f > 0) {
        f = min(f, 1.0f);
        f = f * f * (3 - 2 * f);
        if (!blocked(S, p, d, l - 1e-3f)) add(R, c, n, spot * (k * f / d2), d, 0);
      }
    }
  }
  if (S->lamps > 0) {
    int i = min((int)(rnd(&R->rng) * S->lamps), S->lamps - 1);
    Floats Q = S->rect + i * 15;
    float a = rnd(&R->rng) * 2 - 1, e = rnd(&R->rng) * 2 - 1;
    float3 u = vload3(1, Q), v = vload3(2, Q);
    float3 d = vload3(0, Q) + u * a + v * e - p;
    float d2 = dot(d, d) + 1e-3f, l = sqrt(d2);
    d /= l;
    float k = dot(n, d), cl = -dot(vload3(3, Q), d);
    if (k > 0 && cl > 0 && !blocked(S, p, d, l - 6e-3f)) {
      k *= cl * 4 * length(u) * length(v) * S->lamps / (d2 * M_PI_F);
      add(R, c, n, vload3(4, Q) * k, d, 0);
    }
  }
}

static float band(float v, float at, float half_, float soft) {
  float t = clamp((half_ - fabs(v - at)) / soft + 0.5f, 0.0f, 1.0f);
  return t * t * (3 - 2 * t);
}

static float studio(const Scene *S, float3 d) {
  float way = atan2(d.x, d.z), up = d.y / sqrt(d.x * d.x + d.z * d.z + 1e-6f);
  float pane = band(way, -0.62f, 0.13f, 0.05f) * band(up, 0.42f, 0.55f, 0.12f) +
               0.35f * band(way, 0.85f, 0.05f, 0.05f) * band(up, 0.3f, 0.5f, 0.15f);
  return 0.10f + 0.85f * band(up, 0.75f, 0.6f, 0.5f) + pane * S->look[24];
}

static void shine(const Scene *S, Ray *R, float3 x, float3 n, float3 l,
                  float3 power, float far, float through) {
  float c = dot(n, l), side = c < 0 ? -1.0f : 1.0f, white;
  float s = gleam(R->v, n * side, l, 0.24f, &white);
  s *= (0.04f + 0.96f * white) * fabs(c) * through;
  if (s < 2e-3f || blocked(S, x + l * 0.02f, l, far)) return;
  R->glint += power * (far > 1e20f ? s : s / (far * far));
}

static void glint(const Scene *S, Ray *R, float3 x, float3 n, float3 d,
                  float through) {
  Floats L = S->look;
  R->v = -d;
  float dn = dot(n, d);
  if (dn < 0) {
    float3 r = d - 2 * dn * n;
    if (r.z > 0) {
      float c = 1 + dn, c2 = c * c;
      R->glint += vload3(0, L + 10) * ((0.05f + 0.95f * c2 * c2 * c) * through *
                                       studio(S, r) * 0.9f);
    }
  }
  if (L[3] > 0) shine(S, R, x, n, vload3(0, L), vload3(0, L + 3), 1e29f, through);
  if (L[19] > 0) {
    float3 a = vload3(0, L + 13) - x;
    float l = length(a);
    shine(S, R, x, n, a / l, vload3(0, L + 19), l, through);
  }
}

static float tone(const Surf *s) {
  return log(0.3f * s->c.x + 0.59f * s->c.y + 0.11f * s->c.z + 0.02f);
}

static float rise(const Scene *S, const Hit *h, float3 a, float here, float k,
                  float most) {
  if (h->id >= 0) {
    Floats I = h->id >= S->still ? S->own + (h->id - S->still) * INST
                                 : S->inst + h->id * INST;
    a = turn(I + 5, a);
  }
  Surf s;
  surface(S, h->id, h->l + a * 0.0032f, h->face, &s);
  return clamp((tone(&s) - here) * k, -most, most);
}

static void sample(const Scene *S, Ray *R, float u, float v, float aspect,
                   float *seen, bool *glassy) {
  const float3 eye = (float3)(-0.28f, 3.0f, 7.5f);
  R->light = R->glint = (float3)(0, 0, 0);
  R->dull = 0;
  *glassy = false;
  float3 d = normalize((float3)((u - 0.5f) * 3.9f * aspect,
                                1.25f + (0.5f - v) * 3.9f - eye.y, 1 - eye.z));
  float3 o = eye, through = (float3)(1, 1, 1);
  Hit h;
  for (int depth = 0; depth < 6; depth++) {
    h.t = 1e30f;
    trace(S, o, d, &h, false);
    if (h.id == NONE) {
      float3 c = (float3)(0, 0, 0);
      if (d.z < 0) {
        float t = -o.z / d.z;
        c = outside(S, o.x + d.x * t, o.y + d.y * t);
      }
      for (int k = 0; k < 10; k++) seen[k] = 0;
      seen[3] = c.x;
      seen[4] = c.y;
      seen[5] = c.z;
      seen[9] = 20;
      R->light = c * through + R->glint;
      return;
    }
    if (h.id != GLASS) break;
    *glassy = true;
    float c = fabs(dot(h.n, d)), e = 1 - c;
    float f = 0.03f + 0.97f * e * e * e * e * e;
    float3 x = o + d * h.t;
    glint(S, R, x, h.n, d, through.x);
    if (rnd(&R->rng) < f) {
      d -= 2 * dot(d, h.n) * h.n;
      o = x + h.n * 3e-3f;
    } else {
      o = x + d * 3e-3f;
      through *= (float3)(0.965f, 0.975f, 0.97f);
    }
  }
  if (h.id == GLASS) {
    for (int k = 0; k < 10; k++) seen[k] = 0;
    return;
  }
  float3 x = o + d * h.t;
  Surf s;
  surface(S, h.id, h.l, h.face, &s);
  R->g = h.n;
  float clear = clamp((-dot(d, h.n) - 0.12f) * 2, 0.0f, 1.0f);
  float relief = relief_of(S, h.id) * clear;
  if (relief > 0 && s.e.x + s.e.y + s.e.z <= 0) {
    float3 n = h.n, a = fabs(n.x) > 0.7f ? (float3)(0, 1, 0) : (float3)(1, 0, 0);
    a = normalize(a - dot(a, n) * n);
    float3 b = cross(n, a);
    float here = tone(&s), k = relief / 0.0032f, most = 0.2f * clear;
    float p = rise(S, &h, a, here, k, most), q = rise(S, &h, b, here, k, most);
    h.n = normalize(n - p * a - q * b);
  }
  float3 n = h.n;
  vstore3(s.c, 0, seen);
  vstore3(s.e, 1, seen);
  vstore3(n, 2, seen);
  seen[9] = 7.5f - x.z;
  R->light = s.e;
  float f0 = s.spec * (1 - s.metal);
  float3 c = s.c * (1 - 0.72f * s.metal);
  R->v = -d;
  R->dull = s.rough;
  R->f = f0 + s.c * s.metal;
  direct(S, R, x, n, c);
  float dull = R->dull;
  R->dull = 0;

  bool gloss = dull < 0.55f, mirrors = false;
  float3 b, bc = c;
  if (gloss && rnd(&R->rng) < 0.5f) {
    mirrors = true;
    float dn = dot(d, n), wide = 1.7f * dull * dull;
    b = d - 2 * dn * n;
    b.x += (rnd(&R->rng) - 0.5f) * wide;
    b.y += (rnd(&R->rng) - 0.5f) * wide;
    b.z += (rnd(&R->rng) - 0.5f) * wide;
    float e = 1 - fabs(dn), e2 = e * e, w = e2 * e2 * e * (1 - dull);
    bc = 2 * (R->f + (1 - R->f) * w);
  } else {
    float a = 2 * M_PI_F * rnd(&R->rng), q = rnd(&R->rng), r = sqrt(q);
    float3 up = fabs(n.x) > 0.5f ? (float3)(0, 1, 0) : (float3)(1, 0, 0);
    float3 t = normalize(cross(up, n)), w = cross(n, t);
    b = t * (cos(a) * r) + w * (sin(a) * r) + n * sqrt(1 - q);
    if (gloss) bc *= 2;
  }
  b = normalize(b);
  Floats L = S->look;
  float far = clamp((x.x + 3.4f) / 4.6f, 0.0f, 1.0f);
  float3 amb = vload3(0, L + 10) * (1 - L[26] * (1 - far * far * (3 - 2 * far)));
  Hit h2;
  h2.t = 1e30f;
  trace(S, x + n * 2e-3f, b, &h2, false);
  if (h2.id == NONE || h2.id == GLASS) {
    if (b.z > 0 || h2.id == GLASS)
      R->light += bc * amb * (mirrors ? studio(S, b) : 1.0f);
  } else {
    Surf t;
    surface(S, h2.id, h2.l, h2.face, &t);
    direct(S, R, x + b * h2.t, h2.n, bc * t.c);
    R->light += bc * t.c * amb * 0.55f;
  }
  R->light = R->light * through + R->glint;
}

__kernel void film(__global float *out, Floats inst, Floats looks, Ints moments,
                   Floats rects, Floats glasses, Floats parts, Ints faces,
                   Floats planes, __global const ushort8 *tex,
                   __global const uchar4 *atlas, __global const uchar4 *glow,
                   Floats depths, int still, int all, int w, int h, int spp,
                   int more, uint seed, float4 stage, float most) {
  int x = get_global_id(0), y = get_global_id(1);
  Scene S;
  S.inst = inst; S.looks = looks; S.moments = moments; S.rects = rects;
  S.glasses = glasses; S.parts = parts; S.faces = faces; S.planes = planes;
  S.tex = tex; S.atlas = atlas; S.glow = glow; S.depths = depths;
  S.still = still;
  Ray R;
  R.rng = mixed(mixed(seed + 1) ^ mixed(y * w + x + 77)) | 1;
  for (int i = 0; i < 4; i++) rnd(&R.rng);
  for (int i = 0; i < 12; i++) R.starts[i] = rnd(&R.rng);
  float sum[13], seen[10];
  for (int k = 0; k < 13; k++) sum[k] = 0;
  float mine = (x % 2 * 2 + y % 2 + 0.5f) / 4;
  int n = spp;
  for (int s = 0; s < n; s++) {
    int m = min((int)((s % spp + mine) / spp * all), all - 1);
    S.look = looks + m * LOOK;
    S.rect = rects + m * LAMPS * 15;
    S.glass = glasses + m * 2 * 5;
    S.own = inst + moments[m * 4] * INST;
    S.count = moments[m * 4 + 1];
    S.lamps = moments[m * 4 + 2];
    S.panes = moments[m * 4 + 3];
    R.count = s;
    bool glassy;
    float u = stage.x + (x + rnd(&R.rng)) / w * stage.z;
    float v = stage.y + (y + rnd(&R.rng)) / h * stage.w;
    sample(&S, &R, u, v, 16.0f / 9.0f, seen, &glassy);
    if (glassy) n = spp * more;
    sum[0] += min(R.light.x, most);
    sum[1] += min(R.light.y, most);
    sum[2] += min(R.light.z, most);
    for (int k = 0; k < 10; k++) sum[3 + k] += min(seen[k], k == 9 ? 20.0f : 4.0f);
  }
  __global float *to = out + (size_t)(y * w + x) * 13;
  for (int k = 0; k < 13; k++) to[k] = sum[k] / n;
}
