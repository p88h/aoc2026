// Shared lighting: ambient + directional + point lights, Blinn-Phong specular,
// optional exponential fog. Colour = texture * colDiffuse * vertex colour; alpha untouched.

in vec3 fragPosition;
in vec2 fragTexCoord;
in vec4 fragColor;
in vec3 fragNormal;

uniform sampler2D texture0;
uniform vec4 colDiffuse;

uniform vec3 ambient;                    // added as-is
uniform vec3 viewPos;
uniform int lightCount;
uniform int lightType[MAX_LIGHTS];       // 0 directional, 1 point
uniform vec3 lightVec[MAX_LIGHTS];       // direction the light travels, or position
uniform vec3 lightColor[MAX_LIGHTS];     // rgb * intensity
uniform float lightRange[MAX_LIGHTS];    // point: half intensity at this distance (0 = no falloff)
uniform vec2 specular;                   // strength, shininess
uniform vec4 fog;                        // rgb, a = density (0 = off)

out vec4 finalColor;

void main() {
#ifdef VOXELS
  vec4 base = fragColor;
#else
  vec4 base = texture(texture0, fragTexCoord) * colDiffuse * fragColor;
#endif
  vec3 n = normalize(fragNormal);
  if (!gl_FrontFacing) n = -n;
  vec3 v = normalize(viewPos - fragPosition);
  vec3 diffuse = ambient;
  vec3 spec = vec3(0.0);
  for (int i = 0; i < lightCount; i++) {
    vec3 l;
    float att = 1.0;
    if (lightType[i] == 0) {
      l = -normalize(lightVec[i]);
    } else {
      vec3 d = lightVec[i] - fragPosition;
      float dist = length(d);
      l = d / max(dist, 1e-4);
      if (lightRange[i] > 0.0) { float q = dist / lightRange[i]; att = 1.0 / (1.0 + q * q); }
    }
    float ndl = max(dot(n, l), 0.0);
    diffuse += lightColor[i] * (ndl * att);
    if (ndl > 0.0 && specular.x > 0.0)
      spec += lightColor[i] * (pow(max(dot(n, normalize(l + v)), 0.0), specular.y) * specular.x * att);
  }
  vec3 rgb = base.rgb * diffuse + spec;
  if (fog.a > 0.0) {
    float f = fog.a * length(viewPos - fragPosition);
    rgb = mix(fog.rgb, rgb, exp(-f * f));
  }
  finalColor = vec4(rgb, base.a);
}
