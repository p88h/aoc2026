// Instanced unit cube: one draw call for every voxel in a batch.
// Per vertex: position (-0.5..0.5) and normal. Per instance: centre, size, colour.

in vec3 vertexPosition;
in vec3 vertexNormal;
in vec4 vertexColor;                          // per instance (divisor 1)
layout(location = 9) in vec3 instancePos;     // per instance
layout(location = 10) in vec3 instanceSize;   // per instance

uniform mat4 viewProj;
uniform mat4 matModel;                        // rlgl transform (rlPushMatrix etc.), usually identity

out vec3 fragPosition;
out vec2 fragTexCoord;
out vec4 fragColor;
out vec3 fragNormal;

void main() {
  vec4 world = matModel * vec4(instancePos + vertexPosition * instanceSize, 1.0);
  fragPosition = world.xyz;
  fragTexCoord = vec2(0.0);
  fragColor = vertexColor;
  fragNormal = mat3(matModel) * vertexNormal;  // axis-aligned boxes: scaling keeps face normals
  gl_Position = viewProj * world;
}
