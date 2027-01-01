//
// Draws what hangs on bones. In each picture: body_bones() for room, bone_set() for each of them, body_add() for
// each thing that hangs there. bodies_send() draws it all, one call for each model.
//

Body_Head   :: struct { magic:u32; sets,rigs,bones,models,parts,sockets,moves,frames,order,corners:s32; }
Body_Set    :: struct { name:[20]u8; }
Body_Rig    :: struct { name:[28]u8; first,count:s32; }
Body_Bone   :: struct { rest,back:Pose_Joint; }               // back: from the world to the bone, when it was made
Body_Model  :: struct { name:[28]u8; rig,first:s32; count,fine:s16; low,high:V3; }   // fine: its corners are in steps of 2^(fine-20) m
Body_Part   :: struct { set,glass,first,count:s32; }
Body_Socket :: struct { model,which:s32; at:V3; }        // 0 muzzle, 1 where cases come out, 2 the left hand
BODY_MAGIC :: 0x424f4432;
body_head:    Body_Head;
body_sets:    [24] Body_Set;
body_rigs:    [128] Body_Rig;
body_rest:    [512] Body_Bone;
body_models:  [192] Body_Model;
body_parts:   [256] Body_Part;
body_sockets: [64] Body_Socket;
body_moves:   [8] Clip;                // of the parachute
chute_joints: [2400] Pose_Joint;
body_looks:   [24] Pictures;
bodies_ready: bool;

bodies_open :: ()->bool {
    if bodies_ready return true;
    h:=*body_head; file:=find_file("bodies"); at:=size_of(Body_Head);
    if !file || !read_file(file,h,at) || h.magic!=BODY_MAGIC || h.sets>body_sets.count || h.rigs>body_rigs.count || h.bones>body_rest.count || h.models>body_models.count || h.parts>body_parts.count ||
        h.sockets>body_sockets.count || h.moves>body_moves.count || h.frames>chute_joints.count || h.order>CARD_BODY_ORDER || h.corners>CARD_BODY_CORNERS { print("bodies.bin is missing\n"); return false; }
    take :: (file:s32,to:*void,bytes:int,at:*int)->bool { if !read_file(file,to,bytes,at.*) return false; at.*+=bytes; return true; }
    if !take(file,body_sets.data,h.sets*size_of(Body_Set),*at) || !take(file,body_rigs.data,h.rigs*size_of(Body_Rig),*at) || !take(file,body_rest.data,h.bones*size_of(Body_Bone),*at) ||
        !take(file,body_models.data,h.models*size_of(Body_Model),*at) || !take(file,body_parts.data,h.parts*size_of(Body_Part),*at) || !take(file,body_sockets.data,h.sockets*size_of(Body_Socket),*at) ||
        !take(file,body_moves.data,h.moves*size_of(Clip),*at) || !take(file,chute_joints.data,h.frames*size_of(Pose_Joint),*at) || !take(file,card_body_order.data,h.order*4,*at) ||
        !take(file,card_body_corners.data,h.corners*size_of(Card_Body_Corner),*at) { print("bodies.bin cannot be read\n"); return false; }
    upload("card_body_order",0,h.order); upload("card_body_corners",0,h.corners);
    for i:0..cast(int)h.sets-1 body_looks[i]=look_named(text_of(body_sets[i].name));
    for *m:item_models m.*=body_named(ITEM_MODELS[it_index]);
    for *m:gun_models { m.*= -1; for item:1..59 if gun_number(cast(u32)item)==cast(u32)it_index m.*=item_models[item]; }
    people_models_open(); things_open();
    bodies_ready=true; return true;
}
body_named :: (name:string)->s16 {
    for i:0..cast(int)body_head.models-1 if text_of(body_models[i].name)==name return cast(s16)i;
    print("bodies.bin has no %\n",name); return 0;
}
// By the numbers of the rules, which shared/rules/item_names.jai has as well
ITEM_MODELS :: string.["loot_bag","gun_rifle","gun_shotgun","gun_heavy","gun_magnum","gun_hunting","loot_ammo_rifle","loot_ammo_shells","loot_ammo_heavy","loot_ammo_magnum","loot_ammo_hunting",
    "loot_helmet_tactical","loot_pack_small","loot_pack_military","loot_vest_makeshift","loot_vest_laminated","frag","molotov","gas","smoke","loot_fuel","loot_bandage","loot_medkit","supply_crate",
    "loot_pack_waist","loot_cloth","loot_tape","loot_scrap","loot_fabric","loot_gel","loot_ghillie","loot_shirt","loot_pants","loot_gloves","loot_shoes","loot_mask","loot_glasses","loot_hat",
    "loot_battery","loot_sparkplugs","loot_headlights","loot_turbo","loot_helmet_motorcycle","gun_pistol_a","gun_pistol_b","gun_pistol_c","loot_ammo_45","loot_ammo_380","loot_ammo_9","loot_carkey",
    "gun_bow_makeshift","gun_bow_wood","gun_bow_recurve","gun_knife","gun_machete","loot_arrows","arrow_explosive","arrow_fire","loot_shoes_fast","loot_sneakers"];
item_models: [60] s16;
gun_models:  [GUNS+1] s16;

// ---- One picture

Body_Mode :: enum u8 { FAR; NEAR; HAND; SHADOW; }   // without a shadow, with one, one's own hands, and nothing but the shadow
BODY_MODES :: 4;
Body_Wish :: struct { model:s16; mode:Body_Mode; bone:u32; tint:V3; }
body_wishes: [CARD_BODIES] Body_Wish; body_wish_count:int;
bone_count: int;

bodies_begin :: () { body_wish_count=0; bone_count=0; }
bones_take :: (n:int)->int { if bone_count+n>CARD_BONES return -1; at:=bone_count; bone_count+=n; return at; }
// The bone `of` of a rig is now at j.
bone_set :: (card:int,of:int,j:Pose_Joint) {
    b:=*body_rest[of].back; q:=compose_q(j.q,b.q); p:=v_add(j.at,rot(j.q,b.at));
    c:=*card_bones[card]; c.turn=.{q[0],q[1],q[2],q[3]}; c.at=.{p[0],p[1],p[2],1};
}
bone_turned :: (card:int,at:V3,q:Quat) { c:=*card_bones[card]; c.turn=.{q[0],q[1],q[2],q[3]}; c.at=.{at[0],at[1],at[2],1}; }
body_add :: (model:s16,bone:int,mode:Body_Mode,tint:V3=.[1,1,1]) {
    if model<0 || bone<0 || body_wish_count>=CARD_BODIES return;
    body_wishes[body_wish_count]=.{model,mode,cast(u32)bone,tint}; body_wish_count+=1;
}
// A thing of one piece. All its bones are as they were made. Gives the first of them, to move some afterwards.
thing_add :: (model:s16,at:V3,q:Quat,mode:Body_Mode,tint:V3=.[1,1,1])->int {
    if model<0 return -1; n:=cast(int)body_rigs[body_models[model].rig].count; b:=bones_take(n); if b<0 return -1;
    for i:0..n-1 bone_turned(b+i,at,q);
    body_add(model,b,mode,tint); return b;
}
// Moves one bone of such a thing, in the space of the thing: first turned around where it was made, then shifted.
thing_bone :: (model:s16,bone:int,which:int,at:V3,q:Quat,shift:V3,turn:Quat) {
    if bone<0 return; of:=cast(int)body_rigs[body_models[model].rig].first+which; j:=body_rest[of].rest;
    j.q=compose_q(turn,j.q); j.at=v_add(j.at,shift); bone_set(bone+which,of,.{v_add(at,rot(q,j.at)),compose_q(q,j.q)});
}
model_socket :: (model:s16,which:int)->V3 { for i:0..cast(int)body_head.sockets-1 { s:=*body_sockets[i]; if s.model==model && s.which==which return s.at; } none:V3; return none; }

body_first: [192][BODY_MODES] s32;
bodies_send :: () {
    if !body_wish_count return;
    many:[192][BODY_MODES]s32; for i:0..body_wish_count-1 { w:=*body_wishes[i]; many[w.model][cast(int)w.mode]+=1; }
    at:s32; for m:0..cast(int)body_head.models-1 for k:0..BODY_MODES-1 { body_first[m][k]=at; at+=many[m][k]; }
    next:=body_first;
    for i:0..body_wish_count-1 { w:=*body_wishes[i]; to:=*next[w.model][cast(int)w.mode]; card_bodies[to.*]=.{w.bone|((cast(u32)body_models[w.model].fine)<<16),w.tint[0],w.tint[1],w.tint[2]}; to.*+=1; }
    upload("card_bodies",0,body_wish_count); upload("card_bones",0,bone_count);
    for m:0..cast(int)body_head.models-1 for k:0..BODY_MODES-1 if many[m][k] {
        d:=*body_models[m]; mode:=cast(Body_Mode)k;
        for p:cast(int)d.first..cast(int)(d.first+d.count)-1 {
            part:=*body_parts[p]; look:=*body_looks[part.set]; if part.glass && mode==.SHADOW continue;
            draw_vertices(ifx mode==.HAND then "hand_corner" else "body_corner",.{shader=ifx part.glass then shader_car_glass else shader_scenery,first=part.first,count=part.count,
                first_thing=body_first[m][k],things=many[m][k],no_shadow=mode==.FAR || mode==.HAND || part.glass!=0,layer=ifx part.glass then Draw_Layer.GLASS else ifx mode==.SHADOW then .SHADOW else .WORLD,
                color=look.color,normal=look.normal,surface=look.surface});
        }
    }
}
shader_car_glass: s32;
