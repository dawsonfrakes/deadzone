//
// What stands in the way and can move or break: doors, panes of glass and barrels.
//
PANEL_DOOR :: 1; PANEL_PANE :: 2;
Solid_Panel :: struct {
    key:u32;                  // placement index
    kind:u8; tilted,roof,glass,metal,hole:bool;
    base:V3;                  // bottom corner on the hinge
    width,height:float;
    u,v,n:V3;                 // closed leaf axes
    q:Quat;                   // full rotation of a tilted leaf or pane
}
Solid_Volume :: struct { key:u32; x,z,dx,dz,span,low,high,r2:float; lid:bool; }
SOLID_PANELS :: 24576;
SOLID_VOLUMES :: 16384;
solid_panels:[SOLID_PANELS]Solid_Panel;
solid_volumes:[SOLID_VOLUMES]Solid_Volume;
solid_panel_first,solid_volume_first:[65537]u32;    // by squares of 64 m
WALK_RADIUS :: 0.27;
// Placement index to panel number plus one, for break events and drawing.
solid_panel_lookup:[PLACEMENT_LIMIT]u16;


Prop_Fixed :: struct { key:u32; pos:V3; barrel:bool; }
fixed_props:[8192]Prop_Fixed;
fixed_count:int;
fixed_lookup:[PLACEMENT_LIMIT]u16;
Cover_Table :: struct { kind:[PLACEMENT_LIMIT]u8; porous:[PLACEMENT_LIMIT]bool; }
cover_table:Cover_Table;

solid_turn :: (q:Quat,v:V3)->V3 {
    x:=q[1]*v[2]-q[2]*v[1]; y:=q[2]*v[0]-q[0]*v[2]; z:=q[0]*v[1]-q[1]*v[0];
    x*=2; y*=2; z*=2;
    return .[v[0]+q[3]*x+q[1]*z-q[2]*y,v[1]+q[3]*y+q[2]*x-q[0]*z,v[2]+q[3]*z+q[0]*y-q[1]*x];
}
solid_tile :: (p:V3)->int {
    x:=clamp(grid(p[0]-112,64)+128,0,255); z:=clamp(grid(p[2]+246,64)+128,0,255);
    return z*256+x;
}
// Out of the list of places. Doors and panes are stored square by square, and so are barrels.
solids_open :: () {
    for *n:solid_panel_first n.*=0; for *n:solid_volume_first n.*=0;
    fixed_count=0;
    for pass:0..1 {
        for i:0..place_count-1 {
            p:=*places[i]; k:=*kinds[p.kind];
            if !pass { cover_table.kind[i]=cast(u8)k.cover; cover_table.porous[i]=k.porous!=0; }
            if k.cover==1 {
                tile:=solid_tile(.[p.x,p.y,p.z]);
                if !pass {
                    solid_volume_first[tile+1]+=1;
                    if fixed_count<fixed_props.count { f:=*fixed_props[fixed_count]; f.key=cast(u32)i; f.pos=.[p.x,p.y,p.z]; f.barrel=k.barrel!=0; fixed_count+=1; fixed_lookup[i]=cast(u16)fixed_count; }
                } else if solid_volume_first[tile]<SOLID_VOLUMES {
                    b:=*solid_volumes[solid_volume_first[tile]]; b.*=.{}; solid_volume_first[tile]+=1;
                    r:=k.reach*0.7071; b.key=cast(u32)i; b.x=p.x; b.z=p.z; b.low=p.y+k.low; b.high=p.y+k.high; b.r2=(r+WALK_RADIUS)*(r+WALK_RADIUS); b.lid=true;
                }
            }
            for j:cast(int)k.first_panel..cast(int)k.first_panel+k.panels-1 {
                from:=*kind_panels[j]; base:=place_point(p,.[from.x,from.y,from.z]); tile:=solid_tile(base);
                if !pass { solid_panel_first[tile+1]+=1; continue; }
                at:=cast(int)solid_panel_first[tile]; if at>=SOLID_PANELS continue;
                solid_panel_first[tile]+=1;
                a:=p.yaw+from.yaw; s:=sin(a); c:=cos(a); q:=*solid_panels[at]; q.*=.{};
                q.key=cast(u32)(PLACES+at); q.kind=cast(u8)from.kind; q.glass=from.kind==PANEL_PANE; q.metal=from.metal!=0;
                q.base=base; q.width=from.width; q.height=from.height; q.u=.[c,0,-s]; q.v=.[0,1,0]; q.n=.[s,0,c]; q.q=.[0,sin(a/2),0,cos(a/2)];
                solid_panel_lookup[q.key]=cast(u16)at+1;
            }
        }
        if !pass { for i:1..65536 { solid_panel_first[i]+=solid_panel_first[i-1]; solid_volume_first[i]+=solid_volume_first[i-1]; } }
    }
    for < i:0..65535 { solid_panel_first[i+1]=solid_panel_first[i]; solid_volume_first[i+1]=solid_volume_first[i]; }
    solid_panel_first[0]=0; solid_volume_first[0]=0;
    if solid_panel_first[65536]>=SOLID_PANELS || solid_volume_first[65536]>=SOLID_VOLUMES print("There are more doors or barrels than there is room for\n");
}

// Trunks and crates on a line. Walls and ground are separate.
solid_fraction :: (start:V3,delta:V3)->float,V3 {
    best,normal:=tree_ray(start,delta,1);
    if supply_count { t,n:=supply_fraction(start,delta); if t<best { best=t; normal=n; } }
    return best,normal;
}
// Nearest door leaf or unbroken pane on a flight segment, with the position
// on its face. Pivots sit at most eight metres from the contact.
solid_panel_hit :: (start:V3,delta:V3,limit:float)->int,float,float,float {
    found:= -1; best:=limit; along,height:float;
    x0:=start[0]+car_min(0,delta[0])-8; x1:=start[0]+car_max(0,delta[0])+8;
    z0:=start[2]+car_min(0,delta[2])-8; z1:=start[2]+car_max(0,delta[2])+8;
    for tz:grid(z0+246,64)..grid(z1+246,64) for tx:grid(x0-112,64)..grid(x1-112,64) {
        if tx< -128 || tx>127 || tz< -128 || tz>127 continue;
        tile:=(tz+128)*256+tx+128;
        for i:cast(int)solid_panel_first[tile]..cast(int)solid_panel_first[tile+1]-1 {
            p:=*solid_panels[i];
            if p.base[0]<x0 || p.base[0]>x1 || p.base[2]<z0 || p.base[2]>z1 continue;
            broken:=net_breaks[p.key];
            if broken && p.kind==PANEL_PANE continue;
            u,v,n:=panel_axes(i);
            if !p.roof && !p.tilted n=.[u[2],0,-u[0]];
            dot:=delta[0]*n[0]+delta[1]*n[1]+delta[2]*n[2];
            if dot<0.0000001 && dot> -0.0000001 continue;
            x:=start[0]-p.base[0]; y:=start[1]-p.base[1]; z:=start[2]-p.base[2];
            t:= -(x*n[0]+y*n[1]+z*n[2])/dot;
            if t<=0 || t>=best continue;
            x+=delta[0]*t; y+=delta[1]*t; z+=delta[2]*t;
            a:=x*u[0]+y*u[1]+z*u[2]; b:=x*v[0]+y*v[1]+z*v[2];
            if a<0 || a>p.width || b<0 || b>p.height || (broken && panel_glass(p,a,b)) || panel_hole(p,a,b) continue;
            found=i; best=t; along=a; height=b;
        }
    }
    return found,best,along,height;
}
// The glazed area inside a commercial door's metal frame, or a whole pane.
panel_glass :: (p:*Solid_Panel,a:float,b:float)->bool {
    return p.glass && (p.kind==PANEL_PANE || (a>0.073 && a<p.width-0.073 && b>0.13 && b<p.height-0.06));
}
// The arched window of a camper door has no glass in the mesh or in its CDT.
panel_hole :: (p:*Solid_Panel,a:float,b:float)->bool {
    if !p.hole || b<1.4 return false;
    x:=(a-0.65)/0.385; y:=car_max(0,(b-1.785)/0.15);
    return x*x+y*y<1 && x> -1 && x<1;
}
// Door state. goal is authoritative, fraction runs at 60 Hz for 0.85 s.
Door_State :: struct { key,serial:u32; fraction:float; open:bool; }
Door_Batch :: struct { count,initial:u32; doors:[16]Door_State; }
NET_DOORS :: 8192;                 // more than the 6,183 leaves in Z2
net_doors:[NET_DOORS]Door_State;
net_door_count:int;
net_door_serial:u32;
net_door_slot:[SOLID_PANELS]u16;   // panel number to door slot plus one
door_moving:[NET_DOORS]u16;
door_moving_count:int;
door_reset :: () {
    for i:0..net_door_count-1 net_door_slot[solid_panel_lookup[net_doors[i].key]-1]=0;
    net_door_count=0; net_door_serial=0; door_moving_count=0;
}
door_set :: (d:Door_State)->bool {
    if d.key>=PLACEMENT_LIMIT || !solid_panel_lookup[d.key] return false;
    panel:=solid_panel_lookup[d.key]-1;
    if solid_panels[panel].kind!=PANEL_DOOR return false;
    slot:=net_door_slot[panel];
    if !slot {
        if net_door_count>=NET_DOORS return false;
        net_door_count+=1; slot=cast(u16)net_door_count; net_door_slot[panel]=slot;
    }
    net_doors[slot-1]=d;
    for i:0..door_moving_count-1 if door_moving[i]==slot-1 return true;
    door_moving[door_moving_count]=slot-1; door_moving_count+=1;
    return true;
}
door_tick :: () {
    kept:=0;
    for i:0..door_moving_count-1 {
        d:=*net_doors[door_moving[i]];
        step:float=1.0/(60*0.85);
        if d.open d.fraction=car_min(1,d.fraction+step); else d.fraction=car_max(0,d.fraction-step);
        if (d.open && d.fraction<1) || (!d.open && d.fraction>0) { door_moving[kept]=door_moving[i]; kept+=1; }
    }
    door_moving_count=kept;
}
door_angle :: (panel:int)->float {
    slot:=net_door_slot[panel];
    if !slot return 0;
    f:=net_doors[slot-1].fraction;
    return f*f*(3-2*f)*1.55;
}
// Current leaf axes. Upright leaves turn about world Y.
solid_tile_of :: (panel:int)->int {
    // Panels are stored in tile order. Find the last tile starting at or before it.
    lo:=0; hi:=65536;
    while hi-lo>1 { mid:=(lo+hi)/2; if solid_panel_first[mid]<=cast(u32)panel lo=mid; else hi=mid; }
    return lo;
}
panel_axes :: (index:int)->V3,V3,V3 {
    p:=*solid_panels[index];
    if p.kind!=PANEL_DOOR || !net_door_slot[index] return p.u,p.v,p.n;
    a:=door_angle(index); cs:=car_cos(a); sn:=car_sin(a);
    if p.tilted return solid_turn(p.q,.[sn,0,cs]),p.v,solid_turn(p.q,.[cs,0,-sn]);
    return .[p.u[0]*cs+p.u[2]*sn,0,p.u[2]*cs-p.u[0]*sn],p.v,p.n;
}
// Lowest serials first, so a cumulative acknowledgement is always safe.
door_batch :: (batch:*Door_Batch,after:u32) {
    batch.count=0;
    if after==net_door_serial return;
    last:=after;
    while batch.count<batch.doors.count {
        best:*Door_State;
        for i:0..net_door_count-1 {
            d:=*net_doors[i];
            if d.serial>last && (!best || d.serial<best.serial) best=d;
        }
        if !best return;
        batch.doors[batch.count]=best.*; batch.count+=1; last=best.serial;
    }
}
