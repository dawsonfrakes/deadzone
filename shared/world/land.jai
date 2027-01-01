//
// The county: its ground, what stands on it, and what of that is in the way.
//
// .pack/bake.py makes land.bin and world.bin out of the models and lists of the map. Both sides read them once.
// Ground is a height every four metres. Everything else is a list of places, each of a kind, and a kind has
// its walls, doors, windows and spots for loot around its own middle.
//

LAND_X :: 112.0; LAND_Z :: -246.0;      // the middle
LAND_HALF   :: 4096;                    // metres from there to each side
LAND_CELLS  :: 2048;
LAND_POINTS :: LAND_CELLS+1;
LAND_CELL   :: 4.0;
LAND_STEP   :: 0.02;                    // of a height
LAND_FAR    :: 4095.65;                 // so far one can go

// The heights are in card_heights, two in each number, so that the graphics card has them as well.
LAND_HEIGHT_BYTES :: LAND_POINTS*LAND_POINTS*2;
land_ground:  [LAND_CELLS*LAND_CELLS] u8;        // the surface of each cell, see SURFACES

Place :: struct { x,y,z,yaw:float; kind:u32; }
Kind  :: struct {
    first_face,faces,first_panel,panels,first_spot,spots:s32;
    cover:u32;      // 0 stands for ever, 1 a barrel, 3 to 6 whatever a car runs over: two-sided, wood, wire, metal
    porous:u32;     // bullets go through
    barrel:u32;     // it blows up
    building:u32;
    reach,low,high:float;
    name:[20]u8;
}
Kind_Face  :: struct { a,b,c:V3; surface:u32; }
Kind_Panel :: struct { x,y,z,yaw,width,height:float; kind,metal:u32; }
Kind_Spot  :: struct { x,y,z:float; kind:u32; }
Tree       :: struct { x,y,z,yaw:float; kind:u32; }
Tree_Kind  :: struct { radius,top,height:float; name:[20]u8; }
Town       :: struct { x,z,r:float; name:[28]u8; }

PLACES :: 40000; KINDS :: 96; KIND_FACES :: 40000; KIND_PANELS :: 2048; KIND_SPOTS :: 2048;
TREES  :: 60000; TREE_KINDS :: 16; TOWNS :: 32;
places:      [PLACES] Place;           place_count: int;
kinds:       [KINDS] Kind;             kind_count: int;
kind_faces:  [KIND_FACES] Kind_Face;
kind_panels: [KIND_PANELS] Kind_Panel;
kind_spots:  [KIND_SPOTS] Kind_Spot;
trees:       [TREES] Tree;             tree_count: int;
tree_kinds:  [TREE_KINDS] Tree_Kind;
towns:       [TOWNS] Town;             town_count: int;

// Everything that can break has a number: first the places, and then doors and panes.
PLACEMENT_LIMIT :: PLACES+SOLID_PANELS;

Land_Head :: struct { magic:u32; places,kinds,faces,panels,spots,trees,tree_kinds,towns,cars:s32; }
LAND_MAGIC :: 0x444c5a31;

land_loaded: bool;
land_open :: ()->bool {
    if land_loaded return true;
    file:=find_file("land"); n:=LAND_HEIGHT_BYTES;
    if !file || !read_file(file,card_heights.data,n) || !read_file(file,land_ground.data,size_of(type_of(land_ground)),n) { print("land.bin is missing\n"); return false; }
    file=find_file("world"); h:Land_Head; at:=size_of(Land_Head);
    if !file || !read_file(file,*h,at) || h.magic!=LAND_MAGIC { print("world.bin is missing\n"); return false; }
    if h.places>PLACES || h.kinds>KINDS || h.faces>KIND_FACES || h.panels>KIND_PANELS || h.spots>KIND_SPOTS || h.trees>TREES || h.tree_kinds>TREE_KINDS || h.towns>TOWNS || h.cars>PARK_ROWS {
        print("world.bin has more than there is room for\n"); return false;
    }
    take :: (file:s32,to:*void,bytes:int,at:*int)->bool { if bytes && !read_file(file,to,bytes,at.*) return false; at.*+=bytes; return true; }
    ok:=take(file,places.data,     h.places*size_of(Place),*at);
    ok=ok && take(file,kinds.data, h.kinds*size_of(Kind),*at);
    ok=ok && take(file,kind_faces.data, h.faces*size_of(Kind_Face),*at);
    ok=ok && take(file,kind_panels.data,h.panels*size_of(Kind_Panel),*at);
    ok=ok && take(file,kind_spots.data, h.spots*size_of(Kind_Spot),*at);
    ok=ok && take(file,trees.data,      h.trees*size_of(Tree),*at);
    ok=ok && take(file,tree_kinds.data, h.tree_kinds*size_of(Tree_Kind),*at);
    ok=ok && take(file,towns.data,      h.towns*size_of(Town),*at);
    ok=ok && take(file,park_rows.data,  h.cars*size_of(Park_Row),*at);
    if !ok { print("world.bin is too short\n"); return false; }
    place_count=h.places; kind_count=h.kinds; tree_count=h.trees; town_count=h.towns; park_count=h.cars;
    land_sort_trees();
    solids_open(); emotes_open();
    land_faces_open();
    land_loaded=true;
    return true;
}

// From the middle of a place into the world
place_point :: (p:*Place,a:V3)->V3 {
    s:=sin(p.yaw); c:=cos(p.yaw);
    return .[p.x+a[0]*c+a[2]*s,p.y+a[1],p.z-a[0]*s+a[2]*c];
}

//
// The ground
//

// The cell of a point, and how far into it. False outside of the map.
land_cell :: (x:float,z:float)->bool,int,int,float,float {
    u:=(x-LAND_X+LAND_HALF)/LAND_CELL; v:=(z-LAND_Z+LAND_HALF)/LAND_CELL;
    if !(u>=0 && v>=0 && u<LAND_CELLS && v<LAND_CELLS) return false,0,0,0,0;
    i:=cast(int)u; j:=cast(int)v;
    return true,i,j,u-cast(float)i,v-cast(float)j;
}
land_y :: (i:int,j:int)->float { k:=j*LAND_POINTS+i; return LAND_STEP*cast(float)((card_heights[k>>1]>>cast(u32)((k&1)*16))&0xffff); }
land_point :: (i:int,j:int)->V3 { return .[LAND_X-LAND_HALF+LAND_CELL*cast(float)i,land_y(i,j),LAND_Z-LAND_HALF+LAND_CELL*cast(float)j]; }

// Each cell is two triangles, and the line between them goes from one east to one south.
walk_ground :: (x:float,z:float,hint:float)->float {
    ok,i,j,u,v:=land_cell(x,z); if !ok return hint;
    east:=land_y(i+1,j); south:=land_y(i,j+1);
    if u+v<=1 { a:=land_y(i,j); return a+u*(east-a)+v*(south-a); }
    d:=land_y(i+1,j+1); return d+(1-u)*(south-d)+(1-v)*(east-d);
}
land_surface :: (x:float,z:float)->int {
    ok,i,j:=land_cell(x,z); if !ok return 1;
    return land_ground[j*LAND_CELLS+i];
}
// Where a line goes into the ground: the part of it, and which way is up there.
land_ray :: (from:V3,d:V3,limit:float)->float,V3 {
    none:V3; span:=cast(float)sqrt_fn(d[0]*d[0]+d[2]*d[2]);
    steps:=cast(int)(span*limit/2)+1; before:float;
    if steps>4096 steps=4096;
    for k:0..steps {
        t:=limit*cast(float)k/cast(float)steps; x:=from[0]+d[0]*t; z:=from[2]+d[2]*t;
        h:=walk_ground(x,z,-10000); if from[1]+d[1]*t>h { before=t; continue; }
        if !k return 1,none; // it began below
        lo:=before; hi:=t;
        for 1..12 { m:=(lo+hi)*0.5; if from[1]+d[1]*m<=walk_ground(from[0]+d[0]*m,from[2]+d[2]*m,-10000) hi=m; else lo=m; }
        return hi,land_normal(from[0]+d[0]*hi,from[2]+d[2]*hi);
    }
    return 1,none;
}
land_normal :: (x:float,z:float)->V3 {
    h:=walk_ground(x,z,0);
    n:V3=.[walk_ground(x-0.05,z,h)-walk_ground(x+0.05,z,h),0.1,walk_ground(x,z-0.05,h)-walk_ground(x,z+0.05,h)];
    l:=cast(float)sqrt_fn(n[0]*n[0]+n[1]*n[1]+n[2]*n[2]);
    return .[n[0]/l,n[1]/l,n[2]/l];
}

//
// Squares of 16 metres. What is near is found by them.
//

TILE  :: 16;
TILES :: 2*LAND_HALF/TILE;
land_tile :: (x:float,z:float)->int,int { return grid(x-LAND_X+LAND_HALF,TILE),grid(z-LAND_Z+LAND_HALF,TILE); }

//
// Trees: only their trunks are in the way
//

tree_first: [TILES*TILES+1] u32;        // they are stored square by square
TREE_LEAN :: 1.0;                       // no trunk is thicker
tree_spare: [TREES] Tree;
land_sort_trees :: () {
    for *n:tree_first n.*=0;
    at :: (t:*Tree)->int { u,v:=land_tile(t.x,t.z); return clamp(v,0,TILES-1)*TILES+clamp(u,0,TILES-1); }
    for i:0..tree_count-1 { if trees[i].kind>=TREE_KINDS trees[i].kind=0; tree_spare[i]=trees[i]; tree_first[at(*trees[i])+1]+=1; }
    for i:1..TILES*TILES tree_first[i]+=tree_first[i-1];
    for i:0..tree_count-1 { k:=at(*tree_spare[i]); trees[tree_first[k]]=tree_spare[i]; tree_first[k]+=1; }
    for < i:0..TILES*TILES-1 tree_first[i+1]=tree_first[i];
    tree_first[0]=0;
}
tree_solid :: (t:*Tree)->bool { return tree_kinds[t.kind].radius>0; }

// The first trunk on a line
tree_ray :: (from:V3,d:V3,limit:float)->float,V3 {
    best:=limit; normal:V3;
    z0:=min(from[2],from[2]+d[2]*limit)-TREE_LEAN; z1:=max(from[2],from[2]+d[2]*limit)+TREE_LEAN;
    skip3,v0:=land_tile(0,z0); skip4,v1:=land_tile(0,z1); v0=max(v0,0); v1=min(v1,TILES-1);
    span:=d[0]*d[0]+d[2]*d[2];
    for v:v0..v1 {
        // The part of the line in this row of squares
        x0:=min(from[0],from[0]+d[0]*limit); x1:=max(from[0],from[0]+d[0]*limit);
        if abs(d[2])>0.001 {
            low:=LAND_Z-LAND_HALF+TILE*cast(float)v-TREE_LEAN; high:=low+TILE+2*TREE_LEAN;
            a:=clamp((low-from[2])/d[2],0,limit); b:=clamp((high-from[2])/d[2],0,limit);
            x0=min(from[0]+d[0]*a,from[0]+d[0]*b); x1=max(from[0]+d[0]*a,from[0]+d[0]*b);
        }
        u0:=land_tile(x0-TREE_LEAN,0); u1:=land_tile(x1+TREE_LEAN,0); u0=max(u0,0); u1=min(u1,TILES-1);
        if u0>u1 continue;
        for i:cast(int)tree_first[v*TILES+u0]..cast(int)tree_first[v*TILES+u1+1]-1 {
            t:=*trees[i]; k:=*tree_kinds[t.kind]; r:=k.radius; if r<=0 continue;
            ox:=from[0]-t.x; oz:=from[2]-t.z; c:=ox*ox+oz*oz-r*r; b:=ox*d[0]+oz*d[2];
            if c<=0 || b>=0 || span<=0 continue;
            e:=b*b-span*c; if e<0 continue;
            at:=(-b-cast(float)sqrt_fn(e))/span; if at<0 || at>=best continue;
            y:=from[1]+d[1]*at; if y<t.y-1 || y>t.y+k.height continue;
            best=at; normal=.[(ox+d[0]*at)/r,0,(oz+d[2]*at)/r];
        }
    }
    return best,normal;
}

//
// Walls
//

WALK_REACH   :: 0.32;              // a face is also listed in the bins this far around it: the radius of a body, and a little
FACE_WALL    :: 1; FACE_TOP :: 2; FACE_TERRAIN :: 4; FACE_SHELL :: 8;
FACE_OPEN    :: 0x80000000;        // ground that wheels follow. Hulls pass it.
FACE_SURFACE :: 24;                // seven bits
Walk_Face :: struct { a,b,c:V3; low,high:float; owner,flags:u32; }
face_surface :: (f:*Walk_Face)->u32 { return (f.flags>>FACE_SURFACE)&127; }

LAND_FACES :: 880000;              // of all buildings and props
LAND_LINKS :: 9000000;
LAND_TILES :: 20000;               // squares with a building or prop in them
WALK_SLOTS :: 640;                 // squares around the players, see walk_run
WALK_FRESH :: 384;                 // faces that each of those makes: ground and trunks
WALK_LINKS :: 12288;
BINS       :: TILE*TILE;

land_faces:     [LAND_FACES+WALK_SLOTS*WALK_FRESH] Walk_Face;
land_face_count: int;
land_slots:     [TILES*TILES] u16;              // which of the LAND_TILES it is, plus one
land_slot_count: int;
land_base:      [LAND_TILES+1] u32;             // its first link
land_offsets:   [LAND_TILES*(BINS+1)] u16;      // and where each bin begins behind that
land_links:     [LAND_LINKS] u32;
land_seen:      [LAND_FACES+WALK_SLOTS*WALK_FRESH] u32;   // so that none is looked at twice
land_mark:      u32;

// Works out what kind of face it is. False for one without an area.
face_make :: (f:*Walk_Face,a:V3,b:V3,c:V3,owner:u32,flags:u32)->bool {
    ux:=cast(float64)b[0]-a[0]; uy:=cast(float64)b[1]-a[1]; uz:=cast(float64)b[2]-a[2];
    vx:=cast(float64)c[0]-a[0]; vy:=cast(float64)c[1]-a[1]; vz:=cast(float64)c[2]-a[2];
    nx:=uy*vz-uz*vy; ny:=uz*vx-ux*vz; nz:=ux*vy-uy*vx;
    n2:=nx*nx+ny*ny+nz*nz;
    if n2<=0.0000000001 return false;
    f.a=a; f.b=b; f.c=c; f.owner=owner; f.flags=flags;
    f.low=min(a[1],min(b[1],c[1])); f.high=max(a[1],max(b[1],c[1]));
    if flags&FACE_TERRAIN && ny*ny>=0.3*n2 f.flags|=FACE_OPEN;
    if ny*ny<0.62*0.62*n2 f.flags|=FACE_WALL;
    else if ny>0 f.flags|=FACE_TOP;
    return true;
}
// The bins that it touches, counted from the corner of the map
face_bins :: (f:*Walk_Face)->int,int,int,int {
    x0:=min(f.a[0],min(f.b[0],f.c[0]))-WALK_REACH; x1:=max(f.a[0],max(f.b[0],f.c[0]))+WALK_REACH;
    z0:=min(f.a[2],min(f.b[2],f.c[2]))-WALK_REACH; z1:=max(f.a[2],max(f.b[2],f.c[2]))+WALK_REACH;
    return grid(x0-LAND_X+LAND_HALF,1),grid(x1-LAND_X+LAND_HALF,1),grid(z0-LAND_Z+LAND_HALF,1),grid(z1-LAND_Z+LAND_HALF,1);
}
walk_told: bool;
walk_full :: (what:string) { if !walk_told print("% is full\n",what); walk_told=true; }

land_faces_open :: () {
    land_face_count=0; land_slot_count=0;
    for *s:land_slots s.*=0;
    for i:0..place_count-1 {
        p:=*places[i]; k:=*kinds[p.kind]; owner:u32=ifx k.cover then cast(u32)i+1 else 0;
        for j:cast(int)k.first_face..cast(int)k.first_face+k.faces-1 {
            s:=*kind_faces[j];
            if land_face_count>=LAND_FACES { walk_full("The list of walls"); break i; }
            if face_make(*land_faces[land_face_count],place_point(p,s.a),place_point(p,s.b),place_point(p,s.c),owner,s.surface<<FACE_SURFACE) land_face_count+=1;
        }
    }
    // Count what comes into each bin, then turn the counts into beginnings, then fill in.
    for *n:land_offsets n.*=0;
    for i:0..land_face_count-1 {
        u0,u1,v0,v1:=face_bins(*land_faces[i]);
        for v:max(v0,0)..min(v1,2*LAND_HALF-1) for u:max(u0,0)..min(u1,2*LAND_HALF-1) {
            tile:=(v/TILE)*TILES+u/TILE; slot:=cast(int)land_slots[tile];
            if !slot {
                if land_slot_count>=LAND_TILES { walk_full("The list of squares"); continue; }
                land_slot_count+=1; slot=land_slot_count; land_slots[tile]=cast(u16)slot;
            }
            land_offsets[(slot-1)*(BINS+1)+(v%TILE)*TILE+u%TILE+1]+=1;
        }
    }
    total:u32;
    for s:0..land_slot_count-1 {
        land_base[s]=total; n:=land_offsets.data+s*(BINS+1); sum:int;
        for b:1..BINS { sum+=n[b]; if sum>65535 { walk_full("A square with walls"); sum=65535; } n[b]=cast(u16)sum; }
        total+=cast(u32)sum;
    }
    land_base[land_slot_count]=total;
    if total>LAND_LINKS { print("% bins are needed\n",total); land_slot_count=0; for *s:land_slots s.*=0; return; }
    for i:0..land_face_count-1 {
        u0,u1,v0,v1:=face_bins(*land_faces[i]);
        for v:max(v0,0)..min(v1,2*LAND_HALF-1) for u:max(u0,0)..min(u1,2*LAND_HALF-1) {
            slot:=cast(int)land_slots[(v/TILE)*TILES+u/TILE]; if !slot continue;
            bin:=(v%TILE)*TILE+u%TILE; n:=*land_offsets[(slot-1)*(BINS+1)+bin]; at:=land_base[slot-1]+cast(u32)n.*; if at>=land_base[slot] continue;
            land_links[at]=cast(u32)i; n.*+=1;
        }
    }
    // Each beginning has moved to its end, which is where the next one begins.
    for s:0..land_slot_count-1 { n:=land_offsets.data+s*(BINS+1); for < b:BINS..1 n[b]=n[b-1]; n[0]=0; }
}

//
// Lists of the walls along a line, or in a box. Each comes once.
//

land_list: [32768] u32;
land_list_count: int;
land_begin :: () {
    land_list_count=0; land_mark+=1;
    if !land_mark { for *s:land_seen s.*=0; land_mark=1; }
}
land_add_bin :: (u:int,v:int,low:float,high:float) {
    if u<0 || v<0 || u>=2*LAND_HALF || v>=2*LAND_HALF return;
    slot:=cast(int)land_slots[(v/TILE)*TILES+u/TILE]; if !slot return;
    n:=land_offsets.data+(slot-1)*(BINS+1)+(v%TILE)*TILE+u%TILE; links:=land_links.data+land_base[slot-1];
    for i:cast(int)n[0]..cast(int)n[1]-1 {
        k:=links[i]; if land_seen[k]==land_mark continue;
        f:=*land_faces[k]; if f.low>high || f.high<low || land_list_count>=land_list.count continue;
        land_seen[k]=land_mark;
        land_list[land_list_count]=k; land_list_count+=1;
    }
}
land_box :: (lo:V3,hi:V3) {
    land_begin();
    u0:=grid(lo[0]-LAND_X+LAND_HALF,1); u1:=grid(hi[0]-LAND_X+LAND_HALF,1); v0:=grid(lo[2]-LAND_Z+LAND_HALF,1); v1:=grid(hi[2]-LAND_Z+LAND_HALF,1);
    for v:v0..v1 for u:u0..u1 land_add_bin(u,v,lo[1],hi[1]);
}

// Goes along a line, square by square:
//
//     w:=land_line(from,delta);
//     while land_next(*w,best) for i:0..land_list_count-1 { f:=*land_faces[land_list[i]]; ... }
//
Land_Line :: struct { from,d:V3; at:float; tile_u,tile_v:int; begun:bool; }
land_line :: (from:V3,d:V3)->Land_Line { w:Land_Line; w.from=from; w.d=d; w.tile_u,w.tile_v=land_tile(from[0],from[2]); return w; }
land_next :: (w:*Land_Line,best:float)->bool {
    if !w.begun { w.begun=true; land_begin(); }
    while w.at<=best && w.at<1 {
        // Where the line leaves this square
        x0:=LAND_X-LAND_HALF+TILE*cast(float)w.tile_u; z0:=LAND_Z-LAND_HALF+TILE*cast(float)w.tile_v;
        tu:float=10; tv:float=10;
        if w.d[0]>0 tu=(x0+TILE-w.from[0])/w.d[0]; else if w.d[0]<0 tu=(x0-w.from[0])/w.d[0];
        if w.d[2]>0 tv=(z0+TILE-w.from[2])/w.d[2]; else if w.d[2]<0 tv=(z0-w.from[2])/w.d[2];
        out:=max(w.at,min(tu,tv)); from:=w.at; to:=min(out,1);
        u:=w.tile_u; v:=w.tile_v;
        if tu<=tv w.tile_u+=ifx w.d[0]>0 then 1 else -1; else w.tile_v+=ifx w.d[2]>0 then 1 else -1;
        w.at=ifx out>=1 then cast(float)2 else out;
        if u<0 || v<0 || u>=TILES || v>=TILES || !land_slots[v*TILES+u] continue;
        land_list_count=0;
        land_bins_along(w,u,v,from,to);
        if land_list_count return true;
    }
    return false;
}
land_bins_along :: (w:*Land_Line,tu:int,tv:int,from:float,to:float) {
    x:=w.from[0]+w.d[0]*from-LAND_X+LAND_HALF; z:=w.from[2]+w.d[2]*from-LAND_Z+LAND_HALF;
    u:=clamp(grid(x,1),tu*TILE,tu*TILE+TILE-1); v:=clamp(grid(z,1),tv*TILE,tv*TILE+TILE-1); t:=from;
    ya:=w.from[1]+w.d[1]*from; yb:=w.from[1]+w.d[1]*to; low:=min(ya,yb)-0.01; high:=max(ya,yb)+0.01;
    for 1..2*TILE+2 {
        land_add_bin(u,v,low,high);
        a:float=10; b:float=10;
        if w.d[0]>0 a=(cast(float)(u+1)+LAND_X-LAND_HALF-w.from[0])/w.d[0]; else if w.d[0]<0 a=(cast(float)u+LAND_X-LAND_HALF-w.from[0])/w.d[0];
        if w.d[2]>0 b=(cast(float)(v+1)+LAND_Z-LAND_HALF-w.from[2])/w.d[2]; else if w.d[2]<0 b=(cast(float)v+LAND_Z-LAND_HALF-w.from[2])/w.d[2];
        t=min(a,b); if t>=to return;
        if a<=b u+=ifx w.d[0]>0 then 1 else -1; else v+=ifx w.d[2]>0 then 1 else -1;
        if u<tu*TILE || u>=tu*TILE+TILE || v<tv*TILE || v>=tv*TILE+TILE return;
    }
}

//
// Around the feet all comes together: walls, ground and trunks. The ground alone would be eight million faces, so those
// of a square are made when somebody comes there, and the square that nobody has been in for longest makes room.
//

Walk_Slot :: struct { tile:s32; stamp:u32; first:[BINS+1]u32; links:[WALK_LINKS]u32; }
walk_slots:   [WALK_SLOTS] Walk_Slot;
walk_slot_of: [TILES*TILES] u16;
walk_stamp:   u32;
walk_hand:    int;

walk_slot :: (u:int,v:int)->*Walk_Slot {
    tile:=v*TILES+u; walk_stamp+=1;
    n:=cast(int)walk_slot_of[tile];
    if n { s:=*walk_slots[n-1]; s.stamp=walk_stamp; return s; }
    oldest:=0;
    for k:0..31 {
        i:=(walk_hand+k)%WALK_SLOTS; if !walk_slots[i].tile { oldest=i; break; }
        if !k || walk_slots[i].stamp<walk_slots[oldest].stamp oldest=i;
    }
    walk_hand=(oldest+1)%WALK_SLOTS;
    s:=*walk_slots[oldest]; if s.tile walk_slot_of[s.tile-1]=0;
    s.tile=cast(s32)tile+1; s.stamp=walk_stamp; walk_slot_of[tile]=cast(u16)oldest+1;
    walk_slot_fill(s,oldest,u,v);
    return s;
}
walk_slot_fill :: (s:*Walk_Slot,number:int,u:int,v:int) {
    base:=LAND_FACES+number*WALK_FRESH; fresh:=0;
    add :: (base:int,fresh:*int,a:V3,b:V3,c:V3,flags:u32) {
        if fresh.*>=WALK_FRESH { walk_full("A square with trees"); return; }
        if face_make(*land_faces[base+fresh.*],a,b,c,0,flags) fresh.*+=1;
    }
    cells:=cast(int)(TILE/LAND_CELL);
    for j:max(v*cells-1,0)..min(v*cells+cells,LAND_CELLS-1) for i:max(u*cells-1,0)..min(u*cells+cells,LAND_CELLS-1) {
        flags:=FACE_TERRAIN|((cast(u32)land_ground[j*LAND_CELLS+i])<<FACE_SURFACE);
        e:=land_point(i+1,j); g:=land_point(i,j+1);
        add(base,*fresh,land_point(i,j),g,e,flags);
        add(base,*fresh,land_point(i+1,j+1),e,g,flags);
    }
    for q:max(v-1,0)..min(v+1,TILES-1) for p:max(u-1,0)..min(u+1,TILES-1) for i:cast(int)tree_first[q*TILES+p]..cast(int)tree_first[q*TILES+p+1]-1 {
        t:=*trees[i]; k:=*tree_kinds[t.kind]; if k.radius<=0 continue;
        x:=t.x-LAND_X+LAND_HALF; z:=t.z-LAND_Z+LAND_HALF; r:=k.radius+WALK_REACH; x0:=cast(float)(u*TILE); z0:=cast(float)(v*TILE);
        if x+r<x0 || x-r>x0+TILE || z+r<z0 || z-r>z0+TILE continue;
        for n:0..7 {
            a:=t.yaw+cast(float)n*TAU/8; b:=a+TAU/8;
            p0:V3=.[t.x+k.radius*sin(a),t.y-1.2,t.z+k.radius*cos(a)]; p1:V3=.[t.x+k.radius*sin(b),t.y-1.2,t.z+k.radius*cos(b)];
            q0:=p0; q1:=p1; q0[1]=t.y+k.height; q1[1]=q0[1];
            add(base,*fresh,p0,p1,q1,4<<FACE_SURFACE); add(base,*fresh,p0,q1,q0,4<<FACE_SURFACE);
        }
    }
    // The walls first, in the order of the map, and then the ground. Counts become beginnings as in land_faces_open.
    slot:=cast(int)land_slots[v*TILES+u]; for *n:s.first n.*=0;
    if slot { n:=land_offsets.data+(slot-1)*(BINS+1); for b:0..BINS-1 s.first[b+1]=cast(u32)(n[b+1]-n[b]); }
    for i:base..base+fresh-1 { u0,u1,v0,v1:=face_bins(*land_faces[i]); for y:max(v0-v*TILE,0)..min(v1-v*TILE,TILE-1) for x:max(u0-u*TILE,0)..min(u1-u*TILE,TILE-1) s.first[y*TILE+x+1]+=1; }
    for b:1..BINS s.first[b]+=s.first[b-1];
    if s.first[BINS]>WALK_LINKS { walk_full("A square to walk in"); for *n:s.first n.*=min(n.*,cast(u32)WALK_LINKS); }
    filled:[BINS]u32;
    if slot {
        n:=land_offsets.data+(slot-1)*(BINS+1); links:=land_links.data+land_base[slot-1];
        for b:0..BINS-1 for i:cast(int)n[b]..cast(int)n[b+1]-1 { at:=s.first[b]+filled[b]; if at<s.first[b+1] { s.links[at]=links[i]; filled[b]+=1; } }
    }
    for i:base..base+fresh-1 { u0,u1,v0,v1:=face_bins(*land_faces[i]); for y:max(v0-v*TILE,0)..min(v1-v*TILE,TILE-1) for x:max(u0-u*TILE,0)..min(u1-u*TILE,TILE-1) {
        b:=y*TILE+x; at:=s.first[b]+filled[b]; if at<s.first[b+1] { s.links[at]=cast(u32)i; filled[b]+=1; }
    } }
}
// Everything that a body at this place can touch. The list lasts until hundreds of others were asked for.
walk_run :: (w:*Walk_Patch,x:float64,z:float64)->[]u32 {
    return walk_bin(grid(cast(float)x-LAND_X+LAND_HALF,1),grid(cast(float)z-LAND_Z+LAND_HALF,1));
}
walk_bin :: (u:int,v:int)->[]u32 {
    result:[]u32;
    if u<0 || v<0 || u>=2*LAND_HALF || v>=2*LAND_HALF return result;
    s:=walk_slot(u/TILE,v/TILE); b:=(v%TILE)*TILE+u%TILE;
    result.data=s.links.data+s.first[b]; result.count=cast(int)(s.first[b+1]-s.first[b]);
    return result;
}
