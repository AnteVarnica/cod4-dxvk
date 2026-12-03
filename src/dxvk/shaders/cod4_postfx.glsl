#define COD4_SSAO_STRENGTH    0.82f
#define COD4_SSAO_RADIUS_M    0.55f
#define COD4_SSAO_BIAS        0.038f
#define COD4_CONTACT_STRENGTH 0.40f
#define COD4_SSR_STRENGTH     0.28f
#define COD4_SSR_MAX_DIST     14.0f
#define COD4_SSR_STEPS        20
#define COD4_CAS_SHARPNESS    0.45f
#define COD4_BLOOM_THRESHOLD  0.70f
#define COD4_BLOOM_STRENGTH   0.14f
#define COD4_ACES_BLEND       0.55f
#define COD4_VIBRANCE         0.24f



vec3 cod4_sc_to_linear(vec3 c) {
  if (c_src_color_space == VK_COLOR_SPACE_PASS_THROUGH_EXT) {
    return c_src_is_srgb
      ? max(c, vec3(0.0f))
      : srgb_to_linear(clamp(c, 0.0f, 1.0f));
  }
  return max(sc_rgb_to_nits(c) / SDR_NITS, vec3(0.0f));
}

vec3 cod4_linear_to_sc(vec3 c) {
  if (c_src_color_space == VK_COLOR_SPACE_PASS_THROUGH_EXT) {
    return c_src_is_srgb
      ? c
      : linear_to_srgb(clamp(c, 0.0f, 1.0f));
  }
  return nits_to_sc_rgb(c * SDR_NITS);
}

vec3 cod4_fetch_linear(ivec2 p) {
  ivec2 lo = src_offset;
  ivec2 hi = src_offset + src_extent - ivec2(1);
  vec4 s = input_to_sc_rgb(texelFetch(s_image, clamp(p, lo, hi), 0));
  return cod4_sc_to_linear(s.rgb);
}
float cod4_luma_lin(vec3 c) {
  return dot(max(c, vec3(0.0f)), vec3(0.2126f, 0.7152f, 0.0722f));
}

vec3 cod4_fxaa_linear(ivec2 coord) {
  vec3 rgbM = cod4_fetch_linear(coord);
  vec3 rgbN = cod4_fetch_linear(coord + ivec2( 0, -1));
  vec3 rgbS = cod4_fetch_linear(coord + ivec2( 0,  1));
  vec3 rgbW = cod4_fetch_linear(coord + ivec2(-1,  0));
  vec3 rgbE = cod4_fetch_linear(coord + ivec2( 1,  0));

  float lM = cod4_luma_lin(rgbM);
  float lN = cod4_luma_lin(rgbN);
  float lS = cod4_luma_lin(rgbS);
  float lW = cod4_luma_lin(rgbW);
  float lE = cod4_luma_lin(rgbE);

  float lMin = min(lM, min(min(lN, lS), min(lW, lE)));
  float lMax = max(lM, max(max(lN, lS), max(lW, lE)));
  float contrast = lMax - lMin;

  if (contrast < max(0.035f, lMax * 0.16f))
    return rgbM;

  vec3 rgbNW = cod4_fetch_linear(coord + ivec2(-1, -1));
  vec3 rgbNE = cod4_fetch_linear(coord + ivec2( 1, -1));
  vec3 rgbSW = cod4_fetch_linear(coord + ivec2(-1,  1));
  vec3 rgbSE = cod4_fetch_linear(coord + ivec2( 1,  1));

  float lNW = cod4_luma_lin(rgbNW);
  float lNE = cod4_luma_lin(rgbNE);
  float lSW = cod4_luma_lin(rgbSW);
  float lSE = cod4_luma_lin(rgbSE);

  float edgeVert = abs((0.25f * lNW + 0.5f * lW + 0.25f * lSW) - (0.25f * lNE + 0.5f * lE + 0.25f * lSE));
  float edgeHorz = abs((0.25f * lNW + 0.5f * lN + 0.25f * lNE) - (0.25f * lSW + 0.5f * lS + 0.25f * lSE));
  bool isHorz = edgeHorz >= edgeVert;

  vec3 dirRgb = isHorz ? (0.5f * (rgbN + rgbS)) : (0.5f * (rgbW + rgbE));
  vec3 diagRgb = 0.25f * (rgbNW + rgbNE + rgbSW + rgbSE);
  float blendAmount = clamp(contrast * 1.8f, 0.0f, 0.38f);

  return mix(rgbM, mix(dirRgb, diagRgb, 0.35f), blendAmount);
}


float cod4_fetch_depth_raw(ivec2 p, ivec2 dsize) {
  vec2 uv = (vec2(p - src_offset) + 0.5f) / vec2(max(src_extent, ivec2(1)));
  ivec2 dp = clamp(ivec2(uv * vec2(dsize)), ivec2(0), dsize - ivec2(1));
  return texelFetch(s_depth, dp, 0).r;
}

float cod4_fetch_depth_uv(vec2 uv, ivec2 dsize) {
  ivec2 dp = clamp(ivec2(uv * vec2(dsize)), ivec2(0), dsize - ivec2(1));
  return texelFetch(s_depth, dp, 0).r;
}

float cod4_linearize_depth(float d) {
  const float zNear = 0.12f;
  const float zFar  = 350.0f;
  return (zNear * zFar) / max(zFar - d * (zFar - zNear), 1e-4f);
}

vec3 cod4_view_pos(ivec2 p, float z) {
  vec2 uv = (vec2(p - src_offset) + 0.5f) / vec2(max(src_extent, ivec2(1)));
  vec2 ndc = uv * 2.0f - 1.0f;
  float aspect = float(src_extent.x) / max(float(src_extent.y), 1.0f);
  const float tanHalfFov = 0.65f;
  return vec3(ndc.x * aspect * tanHalfFov * z, ndc.y * tanHalfFov * z, z);
}

vec2 cod4_project_uv(vec3 Q) {
  float aspect = float(src_extent.x) / max(float(src_extent.y), 1.0f);
  const float tanHalfFov = 0.65f;
  vec2 ndc = vec2(Q.x / (Q.z * aspect * tanHalfFov), Q.y / (Q.z * tanHalfFov));
  return ndc * 0.5f + 0.5f;
}

vec3 cod4_aces_filmic(vec3 x) {
  x *= 1.04f;
  return clamp((x * (2.51f * x + 0.03f)) / (x * (2.43f * x + 0.59f) + 0.14f), 0.0f, 1.0f);
}

vec4 cod4_trace_ssr(vec3 P, vec3 N, float ign, ivec2 dsize) {
  vec3 V = normalize(-P);
  vec3 R = reflect(-V, N);

  if (R.z < -0.25f)
    return vec4(0.0f);

  float stepSize = COD4_SSR_MAX_DIST / float(COD4_SSR_STEPS);
  vec3 rayPos = P + N * (0.02f + P.z * 0.005f) + R * (stepSize * (0.25f + ign * 0.75f));
  vec3 prevPos = P;

  for (int i = 0; i < COD4_SSR_STEPS; ++i) {
    if (rayPos.z <= 0.15f)
      break;

    vec2 uv = cod4_project_uv(rayPos);
    if (uv.x < 0.0f || uv.x > 1.0f || uv.y < 0.0f || uv.y > 1.0f)
      break;

    float sampleZ = cod4_linearize_depth(cod4_fetch_depth_uv(uv, dsize));
    float diff = rayPos.z - sampleZ;
    float thickness = max(0.12f, stepSize * 0.85f);

    if (diff > 0.0f && diff < thickness) {
      vec3 lo = prevPos;
      vec3 hi = rayPos;
      for (int b = 0; b < 3; ++b) {
        vec3 mid = 0.5f * (lo + hi);
        vec2 muv = cod4_project_uv(mid);
        float mz = cod4_linearize_depth(cod4_fetch_depth_uv(muv, dsize));
        if (mid.z > mz)
          hi = mid;
        else
          lo = mid;
      }

      vec2 hitUv = cod4_project_uv(hi);
      if (hitUv.x < 0.0f || hitUv.x > 1.0f || hitUv.y < 0.0f || hitUv.y > 1.0f)
        return vec4(0.0f);

      vec2 edge = smoothstep(vec2(0.0f), vec2(0.10f), hitUv)
                * smoothstep(vec2(0.0f), vec2(0.10f), vec2(1.0f) - hitUv);
      float edgeFade = edge.x * edge.y;
      float distFade = 1.0f - smoothstep(COD4_SSR_MAX_DIST * 0.45f, COD4_SSR_MAX_DIST, length(hi - P));

      ivec2 hitPx = src_offset + ivec2(hitUv * vec2(src_extent));
      vec3 hitCol = cod4_fetch_linear(hitPx);
      return vec4(hitCol, edgeFade * distFade);
    }

    prevPos = rayPos;
    rayPos += R * stepSize;
    stepSize *= 1.06f;
  }

  return vec4(0.0f);
}

bool cod4_valid_f(float v) {
  return !(isnan(v) || isinf(v));
}

vec3 cod4_safe_v3(vec3 v, vec3 fallback) {
  bvec3 bad = bvec3(!cod4_valid_f(v.x), !cod4_valid_f(v.y), !cod4_valid_f(v.z));
  return mix(v, fallback, vec3(bad));
}

vec4 cod4_postfx(vec4 center_sc, ivec2 coord) {
  bool fxEnabled = (cod4_flags & 1u) != 0u;
  bool hasDepth  = (cod4_flags & 2u) != 0u;
  uint debugMode = (cod4_flags >> 2u) & 3u;

  if (!fxEnabled && debugMode == 0u)
    return center_sc;

  float ao = 1.0f;
  float zc = 350.0f;
  float rawD = 1.0f;
  vec3 P = vec3(0.0f);
  vec3 N = vec3(0.0f, 0.0f, -1.0f);
  float ign = fract(52.9829189f * fract(dot(vec2(coord), vec2(0.06711056f, 0.00583715f))));
  bool validGeo = false;
  ivec2 dsize = ivec2(1);

  if (hasDepth) {
    dsize = textureSize(s_depth, 0);
    rawD = cod4_fetch_depth_raw(coord, dsize);
    zc   = cod4_linearize_depth(rawD);

    if (rawD < 0.9996f && zc < 180.0f) {
      validGeo = true;
      P = cod4_view_pos(coord, zc);

      float zl = cod4_linearize_depth(cod4_fetch_depth_raw(coord + ivec2(-1, 0), dsize));
      float zr = cod4_linearize_depth(cod4_fetch_depth_raw(coord + ivec2( 1, 0), dsize));
      float zu = cod4_linearize_depth(cod4_fetch_depth_raw(coord + ivec2( 0,-1), dsize));
      float zd = cod4_linearize_depth(cod4_fetch_depth_raw(coord + ivec2( 0, 1), dsize));

      vec3 dx = (abs(zr - zc) < abs(zc - zl))
        ? (cod4_view_pos(coord + ivec2( 1, 0), zr) - P)
        : (P - cod4_view_pos(coord + ivec2(-1, 0), zl));
      vec3 dy = (abs(zd - zc) < abs(zc - zu))
        ? (cod4_view_pos(coord + ivec2( 0, 1), zd) - P)
        : (P - cod4_view_pos(coord + ivec2( 0,-1), zu));
      N = normalize(cross(dy, dx));
      if (dot(N, -P) < 0.0f)
        N = -N;

      float baseAngle = ign * 6.2831853f;
      float pxRadius = clamp((COD4_SSAO_RADIUS_M / max(zc, 0.25f)) * float(src_extent.y) * 0.55f, 3.5f, 42.0f);

      float occ = 0.0f;
      const int TAPS = 24;
      for (int i = 0; i < TAPS; ++i) {
        float fi = (float(i) + 0.5f) / float(TAPS);
        float angle = baseAngle + float(i) * 2.3999632f;
        float r = sqrt(fi) * pxRadius;
        ivec2 sp = coord + ivec2(round(vec2(cos(angle), sin(angle)) * r));

        float zs = cod4_linearize_depth(cod4_fetch_depth_raw(sp, dsize));
        if (!cod4_valid_f(zs) || zs <= 0.001f || zs >= 179.5f || abs(zs - zc) > max(COD4_SSAO_RADIUS_M * 1.5f, zc * 0.15f)) continue;
        vec3 v = cod4_view_pos(sp, zs) - P;
        float dist2 = dot(v, v);
        float dist = sqrt(max(dist2, 1e-6f));
        float vn = dot(N, v) / dist;

        float rangeCheck = 1.0f - smoothstep(COD4_SSAO_RADIUS_M * 0.35f, COD4_SSAO_RADIUS_M * 1.65f, dist);
        occ += max(0.0f, vn - COD4_SSAO_BIAS) * rangeCheck;
      }
      float ssaoDistFade = 1.0f - smoothstep(6.0f, 18.0f, zc);
      occ = clamp((occ / float(TAPS)) * 1.85f * COD4_SSAO_STRENGTH * ssaoDistFade, 0.0f, 0.48f);

      vec2 lightDir = normalize(vec2(-0.45f, -0.89f));
      float contact = 0.0f;
      for (int s = 1; s <= 4; ++s) {
        float stepPx = (float(s) + ign * 0.6f) * clamp(pxRadius * 0.14f, 1.5f, 5.0f);
        ivec2 sp = coord + ivec2(round(lightDir * stepPx));
        float zs = cod4_linearize_depth(cod4_fetch_depth_raw(sp, dsize));
        if (!cod4_valid_f(zs) || abs(zc - zs) > 0.25f) continue;
        float dz = zc - zs;
        if (dz > 0.015f && dz < 0.28f) {
          contact = max(contact, 1.0f - float(s) * 0.2f);
        }
      }

      float distFade = 1.0f - smoothstep(45.0f, 140.0f, zc);
      if (!cod4_valid_f(zc) || zc <= 0.001f || zc >= 179.5f) { occ = 0.0f; contact = 0.0f; }
      N = cod4_safe_v3(N, vec3(0.0f, 0.0f, -1.0f));
      if (dot(N, N) < 0.001f) N = vec3(0.0f, 0.0f, -1.0f);
      float combined = clamp(occ * 0.85f + contact * COD4_CONTACT_STRENGTH * 0.15f, 0.0f, 0.55f);
      ao = 1.0f - combined * distFade;
      ao = cod4_valid_f(ao) ? clamp(ao, 0.28f, 1.0f) : 1.0f;
    }
  }

  float ao_dx = dFdx(ao);
  float ao_dy = dFdy(ao);
  float z_dx  = abs(dFdx(zc));
  float z_dy  = abs(dFdy(zc));
  if (hasDepth && zc < 180.0f) {
    if (z_dx < zc * 0.04f)
      ao += (((coord.x & 1) == 0) ? 0.5f : -0.5f) * ao_dx;
    if (z_dy < zc * 0.04f)
      ao += (((coord.y & 1) == 0) ? 0.5f : -0.5f) * ao_dy;
    ao = clamp(ao, 0.28f, 1.0f);
  }

  if (debugMode == 1u) {
    return vec4(cod4_linear_to_sc(vec3(ao * ao)), center_sc.a);
  }
  if (debugMode == 2u) {
    float vis = hasDepth ? clamp(1.0f - log2(1.0f + zc) / 7.5f, 0.0f, 1.0f) : 0.0f;
    return vec4(cod4_linear_to_sc(vec3(vis)), center_sc.a);
  }

  vec3 c = cod4_sc_to_linear(center_sc.rgb);
  vec3 fxaa_c = cod4_fetch_linear(coord);
  vec3 n = cod4_fetch_linear(coord + ivec2( 0, -1));
  vec3 s = cod4_fetch_linear(coord + ivec2( 0,  1));
  vec3 w = cod4_fetch_linear(coord + ivec2(-1,  0));
  vec3 e = cod4_fetch_linear(coord + ivec2( 1,  0));

  vec3 gc = sqrt(max(fxaa_c, vec3(0.0f)));
  vec3 gn = sqrt(max(n, vec3(0.0f)));
  vec3 gs = sqrt(max(s, vec3(0.0f)));
  vec3 gw = sqrt(max(w, vec3(0.0f)));
  vec3 ge = sqrt(max(e, vec3(0.0f)));

  vec3 mn = min(gc, min(min(gn, gs), min(gw, ge)));
  vec3 mx = max(gc, max(max(gn, gs), max(gw, ge)));
  vec3 amp = sqrt(clamp(min(mn, 1.0f - mx) / max(mx, vec3(1e-4f)), 0.0f, 1.0f));
  float casDistFade = hasDepth ? (1.0f - smoothstep(8.0f, 24.0f, zc)) : 0.0f;
  float peak = -1.0f / mix(8.0f, 5.0f, COD4_CAS_SHARPNESS * casDistFade);
  vec3 weight = amp * peak;
  gc = cod4_safe_v3(gc, vec3(0.0f));
  gn = cod4_safe_v3(gn, gc);
  gs = cod4_safe_v3(gs, gc);
  gw = cod4_safe_v3(gw, gc);
  ge = cod4_safe_v3(ge, gc);
  vec3 cas_g = clamp((gc + weight * (gn + gs + gw + ge)) / (1.0f + 4.0f * weight), 0.0f, 1.0f);
  cas_g = cod4_safe_v3(cas_g, gc);
  vec3 col = cas_g * cas_g;

  ao = 1.0f;
  float lumaPre = dot(col, vec3(0.2126f, 0.7152f, 0.0722f));
  float aoSafe = cod4_valid_f(ao) ? clamp(ao, 0.28f, 1.0f) : 1.0f;
  float aoWeight = mix(aoSafe, 1.0f, smoothstep(0.45f, 1.05f, lumaPre));
  col *= mix(vec3(aoWeight), vec3(aoWeight * aoWeight), 0.22f);

  if (validGeo && zc > 0.35f && zc < 11.0f) {
    vec3 V = normalize(-P);
    float ndv = clamp(dot(N, V), 0.0f, 1.0f);
    float fresnel = pow(1.0f - ndv, 3.0f);
    float floorBias = smoothstep(0.55f, 0.90f, abs(N.y));
    float specHint = smoothstep(0.08f, 0.45f, lumaPre);
    float reflMask = clamp(fresnel * 0.75f + floorBias * 0.35f, 0.0f, 1.0f) * mix(0.45f, 1.0f, specHint);

    reflMask = 0.0f;
    if (reflMask > 0.06f) {
      vec4 ssr = cod4_trace_ssr(P, N, ign, dsize);
      float ssrDistFade = 1.0f - smoothstep(2.5f, 11.0f, zc);
      vec3 ssrRgb = cod4_safe_v3(ssr.rgb, col);
      float ssrAlpha = cod4_valid_f(ssr.a) ? clamp(ssr.a, 0.0f, 1.0f) : 0.0f;
      float ssrFactor = ssrAlpha * reflMask * COD4_SSR_STRENGTH * aoWeight * ssrDistFade;
      col = mix(col, max(col, ssrRgb), clamp(ssrFactor, 0.0f, 0.35f));
    }
  }

  const ivec2 taps[8] = ivec2[8](
    ivec2( 2,  2), ivec2(-2,  2), ivec2( 2, -2), ivec2(-2, -2),
    ivec2( 5,  0), ivec2(-5,  0), ivec2( 0,  5), ivec2( 0, -5)
  );
  vec3 bloom = vec3(0.0f);
  for (int i = 0; i < 8; ++i) {
    vec3 t = cod4_fetch_linear(coord + taps[i]);
    float l = dot(t, vec3(0.2126f, 0.7152f, 0.0722f));
    float soft = max(l - COD4_BLOOM_THRESHOLD, 0.0f) / max(l, 1e-4f);
    bloom += t * soft;
  }
  col += (bloom * 0.125f) * COD4_BLOOM_STRENGTH;

  col = max(col - vec3(0.006f), vec3(0.0f)) * 1.02f;
  vec3 aces = cod4_aces_filmic(col);
  col = mix(col, aces, COD4_ACES_BLEND);

  float luma = dot(col, vec3(0.2126f, 0.7152f, 0.0722f));
  float max_c = max(col.r, max(col.g, col.b));
  float min_c = min(col.r, min(col.g, col.b));
  float sat = max_c - min_c;
  col = mix(vec3(luma), col, 1.0f + COD4_VIBRANCE * (1.0f - clamp(sat, 0.0f, 1.0f)));

  float dither = fract(sin(dot(vec2(coord), vec2(12.9898f, 78.233f))) * 43758.5453f);
  col = max(col + (dither - 0.5f) / 255.0f, vec3(0.0f));

  return vec4(cod4_linear_to_sc(col), center_sc.a);
}
