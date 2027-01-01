//
// Draws the county: which of the land and of all that stands on it is in the picture
//

Scenery_Head  :: struct { magic:u32; sets,drawables,parts,chunks,order,corners:s32; }
Scenery_Set   :: struct { name:[20]u8; cut,double:s32; }
Scenery_Model :: struct { name:[20]u8; first,count:s32; low,high:float; }
Scenery_Part  :: struct { set,first,count:s32; }
Scenery_Chunk :: struct { kind,first,count:s32; x,y,z,reach:float; }    // 0 road, 1 water
SCENERY_MAGIC :: 0x53434e31;
scenery_head:   Scenery_Head;
scenery_sets:   [64] Scenery_Set;
scenery_models: [128] Scenery_Model;
scenery_parts:  [512] Scenery_Part;
scenery_chunks: [1024] Scenery_Chunk;
Pictures :: struct { color,normal,surface:s32; }
scenery_looks:  [64] Pictures;
ground_looks:   [9] Pictures;
road_look:      Pictures;
GROUND_NAMES :: string.["dry_grass","dirt","rock","sand","asphalt","gravel","forest_floor","field","lake_bed"];

scenery_ready: bool;
kind_models:   [KINDS] s16;             // from the numbers of world.bin
tree_models:   [TREE_KINDS][2] s16;     // near and far
kind_far:      [KINDS] float;           // from how far away one sees it
model_door:    [2] s16; model_pane,model_grass: s16;
grass_on := true;
THING_TREES :: 1+PLACES;
THING_DOORS :: THING_TREES+TREES;       // and panes
CARD_DOORS  :: CARD_THINGS-THING_DOORS;

look_named :: (name:string)->Pictures { return .{find_picture(tprint("%_color",name)),find_picture(tprint("%_normal",name)),find_picture(tprint("%_surface",name))}; }
model_named :: (name:string)->s16 {
    for i:0..cast(int)scenery_head.drawables-1 if text_of(scenery_models[i].name)==name return cast(s16)i;
    print("scenery.bin has no %\n",name); return 0;
}
scenery_open :: ()->bool {
    if scenery_ready return true;
    h:=*scenery_head; file:=find_file("scenery"); at:=size_of(Scenery_Head);
    if !file || !read_file(file,h,at) || h.magic!=SCENERY_MAGIC || h.sets>scenery_sets.count || h.drawables>scenery_models.count || h.parts>scenery_parts.count || h.chunks>scenery_chunks.count || h.order>CARD_ORDER || h.corners>CARD_CORNERS { print("scenery.bin is missing\n"); return false; }
    take :: (file:s32,to:*void,bytes:int,at:*int)->bool { if !read_file(file,to,bytes,at.*) return false; at.*+=bytes; return true; }
    ok:=take(file,scenery_sets.data,h.sets*size_of(Scenery_Set),*at) && take(file,scenery_models.data,h.drawables*size_of(Scenery_Model),*at) &&
        take(file,scenery_parts.data,h.parts*size_of(Scenery_Part),*at) && take(file,scenery_chunks.data,h.chunks*size_of(Scenery_Chunk),*at) && take(file,card_order.data,h.order*4,*at);
    if !ok || !read_file(find_file("corners"),card_corners.data,h.corners*size_of(Card_Corner)) { print("corners.bin is missing\n"); return false; }
    upload("card_order",0,h.order); upload("card_corners",0,h.corners);

    for i:0..cast(int)h.sets-1 scenery_looks[i]=look_named(text_of(scenery_sets[i].name));
    for name,i:GROUND_NAMES ground_looks[i]=look_named(tprint("ground_%",name));
    road_look=look_named("road");

    for i:0..kind_count-1 {
        m:=model_named(text_of(kinds[i].name)); kind_models[i]=m; high:=scenery_models[m].high-scenery_models[m].low;
        kind_far[i]=ifx kinds[i].building then cast(float)1800 else ifx high>6 then cast(float)1300 else clamp(70+high*110,90,420);
    }
    for i:0..TREE_KINDS-1 { name:=text_of(tree_kinds[i].name); if !name.count continue; tree_models[i][0]=model_named(name); tree_models[i][1]=model_named(tprint("%_far",name)); }
    model_door[0]=model_named("door_wood"); model_door[1]=model_named("door_metal"); model_pane=model_named("glass"); model_grass=model_named("grass_2");

    // The ground
    upload("card_heights");
    if !read_file(find_file("land"),card_ground.data,LAND_CELLS*LAND_CELLS,LAND_HEIGHT_BYTES+LAND_CELLS*LAND_CELLS) { print("land.bin has no surfaces\n"); return false; }
    upload("card_ground");
    patches_open();

    // Everything that stands
    card_things[0]=.{wide=1,high=1,tint=1};
    for i:0..place_count-1 { p:=*places[i]; m:=scenery_models[kind_models[p.kind]]; soft:=ifx !kinds[p.kind].building && !kinds[p.kind].faces then cast(float)14 else 0; card_things[1+i]=.{p.x,p.y,p.z,p.yaw,1,1,soft,0.9+0.2*cast(float)((i*7919)%101)/100}; if !soft card_things[1+i].tint=1; }
    for i:0..tree_count-1 { t:=*trees[i]; size:=0.86+0.3*cast(float)((i*7907)%97)/96; card_things[THING_TREES+i]=.{t.x,t.y,t.z,t.yaw,size,size,1,0.85+0.3*cast(float)((i*6131)%89)/88}; }
    upload("card_things");
    squares_open();
    scenery_ready=true; return true;
}

//
// Which ones: squares of 128 metres, each with its places and trees
//

SQUARES :: 64; SQUARE :: 128.0;
square_first: [SQUARES*SQUARES+1] u32;
square_list:  [PLACES+TREES] u32;       // numbers in card_things
square_of :: (x:float,z:float)->int { return clamp(grid(z-LAND_Z+LAND_HALF,128),0,SQUARES-1)*SQUARES+clamp(grid(x-LAND_X+LAND_HALF,128),0,SQUARES-1); }
squares_open :: () {
    for *n:square_first n.*=0;
    for i:0..place_count-1 square_first[square_of(places[i].x,places[i].z)+1]+=1;
    for i:0..tree_count-1  square_first[square_of(trees[i].x,trees[i].z)+1]+=1;
    for i:1..SQUARES*SQUARES square_first[i]+=square_first[i-1];
    at:[SQUARES*SQUARES]u32; for *a:at a.*=square_first[it_index];
    for i:0..place_count-1 { s:=*at[square_of(places[i].x,places[i].z)]; square_list[s.*]=cast(u32)(1+i); s.*+=1; }
    for i:0..tree_count-1  { s:=*at[square_of(trees[i].x,trees[i].z)]; square_list[s.*]=cast(u32)(THING_TREES+i); s.*+=1; }
}

// The camera, flat on the ground. A little wider than it is, and all that is close counts as seen, for its shadow.
View_Flat :: struct { eye:Vector3; lx,lz,rx,rz:float; down:bool; }
view_flat: View_Flat;
view_open :: () {
    v:=*view_flat; v.eye=camera.position; half:=atan2(tan(camera.view*0.5)*screen.x,max(screen.y,1))+0.08;
    half=min(half*(1+0.7*abs(camera.pitch)),1.5); v.down=abs(camera.pitch)>0.75;
    a:=camera.yaw+half; b:=camera.yaw-half;
    v.lx=cos(a); v.lz= -sin(a); v.rx= -cos(b); v.rz=sin(b); // the insides of both edges
}
seen_ball :: (x:float,z:float,r:float)->bool {
    v:=*view_flat; if v.down return true; dx:=x-v.eye.x; dz:=z-v.eye.z;
    if dx*dx+dz*dz<r*r return true;
    return dx*v.lx+dz*v.lz> -r && dx*v.rx+dz*v.rz> -r;
}

Seen :: struct { model:s16; near:bool; thing:u32; }
seen: [CARD_SEEN] Seen; seen_count:int;
see :: (model:s16,near:bool,thing:u32) { if seen_count<CARD_SEEN-1 { seen[seen_count]=.{model,near,thing}; seen_count+=1; } }
SCENERY_FAR :: 1800.0; SHADOW_FAR :: 110.0;

scenery_draw :: () {
    if !scenery_ready return;
    view_open(); v:=*view_flat; ex:=v.eye.x; ez:=v.eye.z; seen_count=0;
    zoom:=1.3/max(camera.view,0.05); // a scope sees further
    for j:0..SQUARES-1 for i:0..SQUARES-1 {
        if square_first[j*SQUARES+i]==square_first[j*SQUARES+i+1] continue;
        x:=LAND_X-LAND_HALF+SQUARE*(cast(float)i+0.5); z:=LAND_Z-LAND_HALF+SQUARE*(cast(float)j+0.5);
        d:=sqrt((x-ex)*(x-ex)+(z-ez)*(z-ez)); if d>SCENERY_FAR+91 || (d>230 && !seen_ball(x,z,110)) continue;
        for k:cast(int)square_first[j*SQUARES+i]..cast(int)square_first[j*SQUARES+i+1]-1 {
            n:=square_list[k]; t:=*card_things[n]; dx:=t.x-ex; dz:=t.z-ez; d2:=dx*dx+dz*dz;
            if n>=THING_TREES {
                if d2>1500*1500 || (d2>130*130 && !seen_ball(t.x,t.z,9)) continue;
                far:=cast(int)(d2>80*80*zoom*zoom); see(tree_models[trees[n-THING_TREES].kind][far],d2<SHADOW_FAR*SHADOW_FAR,n);
            } else {
                p:=*places[n-1]; most:=kind_far[p.kind]*min(zoom,3); if d2>most*most || net_breaks[n-1] continue;
                if d2>150*150 && !seen_ball(t.x,t.z,kinds[p.kind].reach+2) continue;
                see(kind_models[p.kind],d2<SHADOW_FAR*SHADOW_FAR,n);
            }
        }
    }
    doors_see();
    scenery_send();
    ground_draw();
    if grass_on { m:=*scenery_models[model_grass]; for p:cast(int)m.first..cast(int)m.first+m.count-1 { part:=*scenery_parts[p]; look:=*scenery_looks[part.set];
        draw_vertices("grass_corner",.{shader=shader_scenery,first=part.first,count=part.count,things=GRASS_SIDE*GRASS_SIDE,no_shadow=true,color=look.color,normal=look.normal,surface=look.surface}); } }
    for i:0..cast(int)scenery_head.chunks-1 {
        c:=*scenery_chunks[i]; if c.kind!=0 continue;
        dx:=c.x-ex; dz:=c.z-ez; far:=2200+c.reach; if dx*dx+dz*dz>far*far || !seen_ball(c.x,c.z,c.reach) continue;
        draw_vertices("road_corner",.{shader=shader_scenery,first=c.first,count=c.count,no_shadow=true,color=road_look.color,normal=road_look.normal,surface=road_look.surface});
    }
}
// Behind everything solid
water_draw :: () {
    for i:0..cast(int)scenery_head.chunks-1 { c:=*scenery_chunks[i]; if c.kind==1 draw_vertices("scenery_corner",.{shader=shader_water,first=c.first,count=c.count,layer=.GLASS,no_shadow=true}); }
}

// Sorts them by model, and asks for each of its parts once
seen_start: [129][2] int;
scenery_send :: () {
    for *s:seen_start { s.*[0]=0; s.*[1]=0; }
    for i:0..seen_count-1 seen_start[seen[i].model][cast(int)seen[i].near]+=1;
    many:[128][2]int; at:=1; // the first is the one at zero
    for m:0..127 for n:0..1 { many[m][n]=seen_start[m][n]; seen_start[m][n]=at; at+=many[m][n]; }
    card_seen[0]=0; next:[128][2]int; for m:0..127 for n:0..1 next[m][n]=seen_start[m][n];
    for i:0..seen_count-1 { s:=*seen[i]; to:=*next[s.model][cast(int)s.near]; card_seen[to.*]=s.thing; to.*+=1; }
    upload("card_seen",0,at);
    for m:0..cast(int)scenery_head.drawables-1 for n:0..1 if many[m][n] {
        d:=*scenery_models[m]; pane:=cast(s16)m==model_pane;
        for p:cast(int)d.first..cast(int)d.first+d.count-1 {
            part:=*scenery_parts[p]; look:=*scenery_looks[part.set];
            draw_vertices(ifx scenery_sets[part.set].cut then "scenery_leaf" else "scenery_corner",.{shader=ifx pane then shader_pane else shader_scenery,first=part.first,count=part.count,
                first_thing=cast(s32)seen_start[m][n],things=cast(s32)many[m][n],no_shadow=n==0 || pane,layer=ifx pane then Draw_Layer.GLASS else .WORLD,color=look.color,normal=look.normal,surface=look.surface});
        }
    }
}
shader_scenery,shader_pane,shader_water,shader_ground_near,shader_ground_far: s32;
shaders_open :: () {
    shader_scenery=find_shader("scenery"); shader_pane=find_shader("pane"); shader_water=find_shader("water");
    shader_ground_near=find_shader("ground_near"); shader_ground_far=find_shader("ground_far");
}

// Doors where they are just now, and panes that are whole
doors_see :: () {
    many:=0; e:=*view_flat.eye; cx:=grid(e.x-LAND_X,64)+128; cz:=grid(e.z-LAND_Z,64)+128;
    for z:max(cz-3,0)..min(cz+3,255) for x:max(cx-3,0)..min(cx+3,255) {
        mid:=LAND_X+64*(cast(float)(x-128)+0.5); miz:=LAND_Z+64*(cast(float)(z-128)+0.5); if !seen_ball(mid,miz,60) continue;
        for i:cast(int)solid_panel_first[z*256+x]..cast(int)solid_panel_first[z*256+x+1]-1 {
            p:=*solid_panels[i]; if many>=CARD_DOORS return; if p.kind==PANEL_PANE && net_breaks[p.key] continue;
            u,skip:=panel_axes(i); t:=*card_things[THING_DOORS+many];
            t.*=.{p.base[0],p.base[1],p.base[2],atan2(-u[2],u[0]),1,1,0,1};
            if p.kind==PANEL_DOOR { see(model_door[cast(int)p.metal],true,cast(u32)(THING_DOORS+many)); }
            else { t.wide=p.width; t.high=p.height; see(model_pane,false,cast(u32)(THING_DOORS+many)); }
            many+=1;
        }
    }
    if many upload("card_things",THING_DOORS,many);
}

//
// The ground, in squares that are larger the further away they are
//

patch_kinds: [SQUARES*SQUARES] u16;     // which surfaces are in each of 128 metres
patch_low,patch_high: [7][SQUARES*SQUARES] float;
patches_open :: () {
    for j:0..SQUARES-1 for i:0..SQUARES-1 {
        bits:u32; low:=100000.0; high:= -100000.0;
        for v:max(j*32-2,0)..min(j*32+33,LAND_CELLS-1) for u:max(i*32-2,0)..min(i*32+33,LAND_CELLS-1) { k:=v*LAND_CELLS+u; bits|=cast(u32)1<<((card_ground[k>>2]>>cast(u32)((k&3)*8))&255); }
        for v:j*32..j*32+32 for u:i*32..i*32+32 { h:=land_y(u,v); low=min(low,h); high=max(high,h); }
        patch_kinds[j*SQUARES+i]=cast(u16)bits; patch_low[0][j*SQUARES+i]=low; patch_high[0][j*SQUARES+i]=high;
    }
    for l:1..6 { n:=SQUARES>>l; for j:0..n-1 for i:0..n-1 {
        low:=100000.0; high:= -100000.0;
        for b:0..1 for a:0..1 { k:=(2*j+b)*SQUARES+2*i+a; low=min(low,patch_low[l-1][k]); high=max(high,patch_high[l-1][k]); }
        patch_low[l][j*SQUARES+i]=low; patch_high[l][j*SQUARES+i]=high;
    } }
}
Patch :: struct { level,i,j:int; }
patch_near: [256] Patch; patch_near_count:int;
patch_add :: (l:int,i:int,j:int,kind:int,at:*int) { if at.*<CARD_PATCHES { card_patches[at.*]=.{cast(float)((i*32)<<l),cast(float)((j*32)<<l),cast(float)(1<<l),cast(float)kind}; at.*+=1; } }
ground_draw :: () {
    patch_near_count=0; at:=0; waiting:[256]Patch; n:=1; waiting[0]=.{6,0,0}; e:=*view_flat.eye;
    while n {
        n-=1; p:=waiting[n]; size:=SQUARE*cast(float)(1<<p.level); k:=p.j*SQUARES+p.i;
        x:=LAND_X-LAND_HALF+size*(cast(float)p.i+0.5); z:=LAND_Z-LAND_HALF+size*(cast(float)p.j+0.5);
        dx:=max(abs(e.x-x)-size*0.5,0); dz:=max(abs(e.z-z)-size*0.5,0); dy:=max(max(e.y-patch_high[p.level][k],patch_low[p.level][k]-e.y),0);
        d:=sqrt(dx*dx+dz*dz+dy*dy); if d>120 && !seen_ball(x,z,size*0.71) continue;
        if p.level && d<size*1.15 && n<252 { for b:0..1 for a:0..1 { waiting[n]=.{p.level-1,2*p.i+a,2*p.j+b}; n+=1; } continue; }
        if !p.level && d<290 && patch_near_count<patch_near.count { patch_near[patch_near_count]=p; patch_near_count+=1; }
        else patch_add(p.level,p.i,p.j,0,*at);
    }
    CORNERS :: (GROUND_SIDE+2)*(GROUND_SIDE+2)*6;
    far:=at; first:[9]int; many:[9]int;
    for kind:0..8 { first[kind]=at; for i:0..patch_near_count-1 { p:=*patch_near[i]; if (patch_kinds[p.j*SQUARES+p.i]>>cast(u16)kind)&1 patch_add(0,p.i,p.j,kind,*at); } many[kind]=at-first[kind]; }
    upload("card_patches",0,at);
    if far draw_vertices("ground_corner",.{shader=shader_ground_far,count=CORNERS,things=cast(s32)far,no_shadow=true});
    for kind:0..8 if many[kind] { l:=*ground_looks[kind]; draw_vertices("ground_corner",.{shader=shader_ground_near,count=CORNERS,first_thing=cast(s32)first[kind],things=cast(s32)many[kind],no_shadow=true,color=l.color,normal=l.normal,surface=l.surface}); }
}
