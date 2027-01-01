//
// What the scripts and the graphics card share
//

// What stands on the map, out of .pack/bake_scenery.py
Card_Corner :: struct { x,y,z:float; normal,tangent:u32; u,v:float; color:u32; }
Card_Thing  :: struct { x,y,z,yaw,wide,high,sway,tint:float; }     // wide and high stretch it
CARD_CORNERS :: 540000; CARD_ORDER :: 1700000; CARD_THINGS :: 104000; CARD_SEEN :: 60000;
card_corners: [CARD_CORNERS] Card_Corner;  @Buffer
card_order:   [CARD_ORDER] u32;            @Buffer
card_things:  [CARD_THINGS] Card_Thing;    @Buffer     // the first stands at zero, then the places, the trees, and doors and panes
card_seen:    [CARD_SEEN] u32;             @Buffer     // those in this picture, for each kind one behind the other

// The ground: two heights in each number, and four surfaces
GROUND_POINTS :: 2049; GROUND_CELLS :: 2048; GROUND_SIDE :: 32;
GROUND_LEFT :: -3984.0; GROUND_TOP :: -4342.0;
card_heights: [GROUND_POINTS*GROUND_POINTS/2+1] u32;  @Buffer
card_ground:  [GROUND_CELLS*GROUND_CELLS/4] u32;      @Buffer
Card_Patch :: struct { x,z,step,kind:float; }         // where it begins in points, points between two of its corners, and the surface it shows
CARD_PATCHES :: 2048;
card_patches: [CARD_PATCHES] Card_Patch;  @Buffer

// Smoke, fire, sparks, blood, tracers and whatever else turns to the eye
Card_Puff :: struct { a,b:Vector3; wide,turn:float; color:Vector4; from,to:Vector2; glow,soft:float; }   // from a to b. If these are one point it is a square
CARD_PUFFS :: 6000;
card_puffs: [CARD_PUFFS] Card_Puff;  @Buffer
GRASS_SIDE :: 120; GRASS_STEP :: 0.62;

// People, guns, cars and all else that is not fixed to the ground hangs on bones. Out of .pack/bake_bodies.py
// Packed: x y; z, weights 2 3; u v; normal, blue; angle of the tangent, its side, red, green; joints, weight 4. The first weight is what the others leave.
Card_Body_Corner :: struct { a,b,c,d,e,f:u32; }
Card_Bone :: struct { turn,at:Vector4; }            // from where it was made to where it is now
Card_Body :: struct { bone:u32;     /* and how fine x y z are, from bit 16 on */ red,green,blue:float; }
CARD_BODY_CORNERS :: 860000; CARD_BODY_ORDER :: 1100000; CARD_BONES :: 24576; CARD_BODIES :: 8192;
card_body_corners: [CARD_BODY_CORNERS] Card_Body_Corner;  @Buffer
card_body_order:   [CARD_BODY_ORDER] u32;                 @Buffer
card_bones:        [CARD_BONES] Card_Bone;                @Buffer
card_bodies:       [CARD_BODIES] Card_Body;               @Buffer
