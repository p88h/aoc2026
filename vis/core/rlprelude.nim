# Included into every module of the visualisation build (see config.nims).
# naylib binds raymath against raymath.h while raylib.h's typedefs are
# unguarded, so a C file that happens to include raymath.h first fails to
# compile ("redefinition of 'Vector2'"). Including raylib.h up front in every
# generated file makes the order irrelevant.
{.emit: """/*INCLUDESECTION*/
#include "raylib.h"
""".}
