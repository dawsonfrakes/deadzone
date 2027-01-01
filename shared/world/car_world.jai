// The fleet and everything a chassis touches: floors, material, scenery and
// other vehicles. Ids are indices into net_vehicles. Slots 1 to 8 are free
// play vehicles. The rest map one to one to the parking places of the map,
// so a car nobody has touched needs a single bit on the wire.
CAR_LOOSE :: 8;
PARK_ROWS :: 250;
VEHICLES :: 1+CAR_LOOSE+PARK_ROWS;
PARK_WORDS :: (PARK_ROWS+31)/32;
Park_Row :: struct { kind:u32; x,y,z,angle,pitch,roll:float; }
park_rows:[PARK_ROWS]Park_Row;
park_count:int;
net_vehicles:[VEHICLES]Vehicle_Frame;
Car_Sum :: struct { x,z:float64; n:int; }
net_parked:[PARK_WORDS]u32;     // rows still at their spawn pose
fleet_ids:[VEHICLES]u16;        // every active vehicle, ascending
fleet_count:int;
// Pads for the handling checks: level concrete or grass without scenery.
car_flat,car_flat_grass:bool;
// The server and the trace test own destruction. A client passes through a
// breaking fence and waits for the event.
car_authority:bool;

fleet_index :: () {
    fleet_count=0;
    for *v:net_vehicles if v.kind { fleet_ids[fleet_count]=cast(u16)it_index; fleet_count+=1; }
}
fleet_clear :: () {
    for *v:net_vehicles v.*=.{};
    for *w:net_parked w.*=0;
    fleet_count=0;
}
park_pose :: (row:int)->Vehicle_Frame {
    r:=*park_rows[row]; v:Vehicle_Frame;
    v.id=cast(u16)(1+CAR_LOOSE+row); v.kind=cast(u8)r.kind; v.gear=1; v.tank=7500;
    v.x=r.x; v.y=r.y; v.z=r.z; v.angle=r.angle; v.pitch=r.pitch; v.roll=r.roll;
    return v;
}
fleet_parked :: (id:int)->bool {
    row:=id-1-CAR_LOOSE;
    return row>=0 && (net_parked[row>>5]>>cast(u32)(row&31))&1!=0;
}
// The first entry, hit or flip ends the free ride on the parking table.
fleet_wake :: (v:*Vehicle_Frame) {
    row:=cast(int)v.id-1-CAR_LOOSE;
    if row>=0 && row<PARK_ROWS net_parked[row>>5]&=~(cast(u32)1<<cast(u32)(row&31));
}
fleet_park :: (row:int) {
    id:=1+CAR_LOOSE+row;
    net_vehicles[id]=park_pose(row);
    net_parked[row>>5]|=cast(u32)1<<cast(u32)(row&31);
}
// The middle of every building with loot. No round may leave one without a car
// within PARK_REACH, at the owner's request. Where the map has no place that near,
// the nearest one always has a car.
PARK_REACH :: 100.0;
Park_Home :: struct { x,z,reach:float; }
park_homes:[4096]Park_Home; park_home_count:int;
park_homes_open :: () {
    if park_home_count return;
    sums:[4096]Car_Sum;
    for i:0..field_count-1 { b:=field_building[i]; if !b || b>=sums.count continue; d:=*field_drops[i]; s:=*sums[b]; s.x+=d.x; s.z+=d.z; s.n+=1; }
    for *s:sums if s.n { park_homes[park_home_count]=.{cast(float)(s.x/cast(float64)s.n),cast(float)(s.z/cast(float64)s.n),0}; park_home_count+=1; }
    for i:0..park_home_count-1 { h:=*park_homes[i]; best:float64=1000000000.0; for r:park_rows { dx:=cast(float64)r.x-h.x; dz:=cast(float64)r.z-h.z; if r.kind && dx*dx+dz*dz<best best=dx*dx+dz*dz; } h.reach=cast(float)d_max(PARK_REACH,d_sqrt(best)+0.1); }
}
park_within :: (h:Park_Home,x:float64,z:float64)->bool { dx:=x-h.x; dz:=z-h.z; return dx*dx+dz*dz<=cast(float64)h.reach*h.reach; }
park_served :: (h:Park_Home)->bool {
    for i:0..fleet_count-1 { c:=*net_vehicles[fleet_ids[i]]; if park_within(h,c.x,c.z) return true; }
    return false;
}
// cruiser.parkingPlan. Fills per class. Half the rounds add one car at the
// Fort station.
fleet_plan :: (seed:u32) {
    rng:=cast(u64)seed%2147483646+1;
    random :: (rng:*u64,n:int)->int { rng.*=rng.**48271%2147483647; return cast(int)(rng.*%cast(u64)n); }
    fill:=int.[70,70,70,50]; // percent of the places of each kind, at the owner's request
    list:[PARK_ROWS]int=---; picked:[PARK_ROWS]int=---; total:=0;
    for kind:1..5 {
        n:=0;
        for *r:park_rows {
            station:=r.x*r.x+r.z*r.z<50*50;
            if (kind==5 && station) || (!station && r.kind==cast(u32)kind) { list[n]=it_index; n+=1; }
        }
        if !n continue;
        want:=1; if kind<5 want=(2*n*fill[kind-1]+100)/200; else if random(*rng,2) want=0;
        for i:0..want-1 {
            j:=i+random(*rng,n-i); row:=list[j]; list[j]=list[i];
            picked[total]=row; total+=1;
        }
    }
    for i:0..total-1 {
        r:=*park_rows[picked[i]];
        fleet_index();
        if !fleet_overlaps(0,cast(int)r.kind,r.x,r.y,r.z,r.angle) fleet_park(picked[i]);
    }
    fleet_index();
    // One more wherever a building has none, beginning at any of them.
    park_homes_open(); if !park_home_count return;
    first:=random(*rng,park_home_count);
    for k:0..park_home_count-1 {
        h:=park_homes[(first+k)%park_home_count]; if park_served(h) continue;
        n:=0; for *r:park_rows if r.kind && park_within(h,r.x,r.z) && !fleet_overlaps(0,cast(int)r.kind,r.x,r.y,r.z,r.angle) { list[n]=it_index; n+=1; }
        if n { fleet_park(list[random(*rng,n)]); fleet_index(); }
    }
}
// Separating axes of both oriented rectangles, including rotated corners.
// Returns the outward normal of least overlap.
fleet_overlaps :: (id:int,kind:int,x:float64,y:float64,z:float64,a:float64)->bool,float64,float64 {
    me:=*car_kinds[kind];
    for i:0..fleet_count-1 {
        other:=cast(int)fleet_ids[i]; if other==id continue;
        c:=*net_vehicles[other];
        dx:=x-c.x; dz:=z-c.z;
        if dx*dx+dz*dz>=49 || c.damage>=100000 continue;
        k:=*car_kinds[c.kind];
        if y>=c.y+k.roof || y+me.roof<=c.y continue;
        depth:float64=1000000.0; nx,nz:float64; apart:=false;
        for j:0..3 {
            angle:=a; if j>1 angle=c.angle;
            u:=d_cos(angle); v:= -d_sin(angle);
            if j&1 { t:=u; u= -v; v=t; angle+=D_PI/2; }
            d:=angle-a; e:=angle-c.angle;
            reach:=d_abs(d_cos(d))*me.width+d_abs(d_sin(d))*me.length+d_abs(d_cos(e))*k.width+d_abs(d_sin(e))*k.length;
            gap:=dx*u+dz*v; over:=reach-d_abs(gap);
            if over<0 { apart=true; break; }
            if over<depth { depth=over; nx=u; nz=v; if gap<0 { nx= -u; nz= -v; } }
        }
        if !apart return true,nx,nz;
    }
    return false,0,0;
}
// vehicle.lua car.blocked. A standing body against every other hull.
fleet_blocked :: (x:float64,y:float64,z:float64,except:int)->bool {
    for i:0..fleet_count-1 {
        id:=cast(int)fleet_ids[i]; if id==except continue;
        c:=*net_vehicles[id]; dx:=x-c.x; dz:=z-c.z;
        if dx*dx+dz*dz>=16 || c.damage>=100000 continue;
        k:=*car_kinds[c.kind];
        if y>=c.y+k.roof || y+1.7<=c.y continue;
        u,v:=car_into(c.angle,dx,dz);
        if d_abs(u)<k.width+0.24 && d_abs(v)<k.length+0.24 return true;
    }
    return false;
}

car_in_bounds :: (x:float64,z:float64)->bool { return d_abs(x-LAND_X)<LAND_FAR-3 && d_abs(z-LAND_Z)<LAND_FAR-3; }
car_height :: (x:float64,z:float64,level:float64)->float64 {
    if car_flat return 0;
    if walk_world return walk_height(x,z,level,WALK_NONE);
    return walk_ground(cast(float)x,cast(float)z,cast(float)level);
}
car_terrain :: (x:float64,z:float64)->float64 {
    if car_flat return 0;
    if walk_world return walk_terrain(x,z);
    return walk_ground(cast(float)x,cast(float)z,0);
}
// Roads are part of the ground here, so no car can get below one.
road_over :: (x:float64,y:float64,z:float64)->float64 { return WALK_NONE; }
road_out :: (x:float64,y:float64,z:float64)->bool,float64,float64 { return false,0,0; }
// town.surface. The highest face from .14 above to .35 below the contact.
car_grass :: (x:float64,y:float64,z:float64)->bool {
    if car_flat return car_flat_grass;
    if !walk_world return false;
    best:=y-0.35; grass:=false;
    for index:walk_run(walk_world,x,z) {
        f:=*land_faces[index];
        if f.low>y+0.14 || f.high<=best || (f.flags&FACE_WALL) continue;
        ax:=cast(float64)f.a[0]; az:=cast(float64)f.a[2];
        bx:=f.b[0]-ax; bz:=f.b[2]-az; cx:=f.c[0]-ax; cz:=f.c[2]-az;
        det:=bz*cx-bx*cz; if det<=0 continue;
        s:=((z-az)*cx-(x-ax)*cz)/det; t:=(bz*(x-ax)-bx*(z-az))/det;
        if s<0 || t<0 || s+t>1 || !walk_solid(f) continue;
        h:=f.a[1]+s*(cast(float64)f.b[1]-f.a[1])+t*(cast(float64)f.c[1]-f.a[1]);
        if h<=best || h>y+0.14 continue;
        best=h; grass=face_surface(f)==2;
    }
    return grass;
}

CAR_FACES :: 8192;
car_seen:[LAND_FACES+WALK_SLOTS*WALK_FRESH]u32; car_mark:u32;
// town.chassisBlocked. Three longitudinal and two transverse segments on
// each of three tiers. The wheels already follow the ground, so open slopes
// scrape the body instead of holding it. drive lets a fence give way.
// Returns contact, a usable outward normal and the height of the segment.
car_hull_blocked :: (c:*Car,x:float64,y:float64,z:float64,angle:float64,grade:float64,bank:float64,drive:bool)->bool,bool,float64,float64,float64 {
    w:=walk_world;
    if car_flat || !w return false,false,0,0,0;
    cs:=d_cos(angle); sn:=d_sin(angle);
    l:=c.k.length; wide:=c.k.width*0.97; if c.kind==CAR_CRUISER { l=2.67; wide=0.945; }
    ex:=d_abs(cs)*wide+d_abs(sn)*l; ez:=d_abs(sn)*wide+d_abs(cs)*l;
    tilt:=l*d_abs(grade)+wide*d_abs(bank);
    x0:=x-ex; x1:=x+ex; z0:=z-ez; z1:=z+ez; low:=y+0.41-tilt; high:=y+1.31+tilt;
    list:[CAR_FACES]u32=---; count:=0; car_mark+=1; if !car_mark { for *m:car_seen m.*=0; car_mark=1; }
    for v:grid(cast(float)z0-LAND_Z+LAND_HALF,1)..grid(cast(float)z1-LAND_Z+LAND_HALF,1) for u:grid(cast(float)x0-LAND_X+LAND_HALF,1)..grid(cast(float)x1-LAND_X+LAND_HALF,1) {
        for index:walk_bin(u,v) {
            if car_seen[index]==car_mark continue;
            car_seen[index]=car_mark; f:=*land_faces[index];
            if f.low>high || f.high<low || (f.flags&FACE_OPEN) || face_surface(f)==10 || face_surface(f)==11 continue;
            fx0:=car_min(f.a[0],car_min(f.b[0],f.c[0])); fx1:=car_max(f.a[0],car_max(f.b[0],f.c[0]));
            fz0:=car_min(f.a[2],car_min(f.b[2],f.c[2])); fz1:=car_max(f.a[2],car_max(f.b[2],f.c[2]));
            if fx0>x1 || fx1<x0 || fz0>z1 || fz1<z0 || !walk_solid(f) continue;
            if count>=CAR_FACES { walk_full("The list of walls around a car"); break v; }
            list[count]=index; count+=1;
        }
    }
    soft:=drive && d_abs(c.speed)>=4;
    for h:float64.[0.41,0.82,1.31] {
        half:float64=0.945; back:float64= -2.64; front:float64=2.67;
        if h>1 { half=0.84; back= -1.55; front=1.05; }
        if c.kind!=CAR_CRUISER {
            half=c.k.width*0.97; if h>1 half=c.k.width*0.82;
            back= -c.k.length; front=c.k.length;
            if h>1 && c.kind!=CAR_ATV { back= -1.6; if c.kind==CAR_TRUCK back= -0.4; front=0.85; }
        }
        for s:0..4 {
            p:=float64.[-half,back]; q:=float64.[-half,front];
            if s==1 { p[0]=0; q[0]=0; } else if s==2 { p[0]=half; q[0]=half; }
            else if s==3 q=.[half,back]; else if s==4 { p[1]=front; q[0]=half; }
            a:V3=.[cast(float)(x+cs*p[0]+sn*p[1]),cast(float)(y+h+p[1]*grade+p[0]*bank),cast(float)(z-sn*p[0]+cs*p[1])];
            b:V3=.[cast(float)(x+cs*q[0]+sn*q[1]),cast(float)(y+h+q[1]*grade+q[0]*bank),cast(float)(z-sn*q[0]+cs*q[1])];
            hit,edge,nx,nz:=car_segment(c,list.data,count,a,b,x,z,soft);
            if hit return true,edge,nx,nz,h;
        }
    }
    return false,false,0,0,0;
}
car_segment :: (c:*Car,list:*u32,count:int,a:V3,b:V3,x:float64,z:float64,soft:bool)->bool,bool,float64,float64 {
    passing:=false;
    while true {
        found:*Walk_Face; at:V3;
        for way:0..1 {
            start:=a; end:=b; if way { start=b; end=a; }
            d:V3=.[end[0]-start[0],end[1]-start[1],end[2]-start[2]]; best:float=1;
            for i:0..count-1 {
                f:=*land_faces[list[i]];
                if passing && car_breakable(f) continue;
                t:=cover_fraction(start,d,f.a,f.b,f.c);
                if t<best && walk_solid(f) { best=t; found=f; }
            }
            if found { for k:0..2 at[k]=start[k]+best*d[k]; break; }
        }
        if found {
            if soft && car_breakable(found) {
                if car_authority && impact_break(found.owner-1,cast(float)d_abs(c.speed),at) continue;
                passing=true; continue;
            }
            u:=cast(float64)found.b[0]-found.a[0]; uy:=cast(float64)found.b[1]-found.a[1]; uz:=cast(float64)found.b[2]-found.a[2];
            v:=cast(float64)found.c[0]-found.a[0]; vy:=cast(float64)found.c[1]-found.a[1]; vz:=cast(float64)found.c[2]-found.a[2];
            nx:=uy*vz-uz*vy; ny:=uz*v-u*vz; nz:=u*vy-uy*v;
            size:=d_sqrt(nx*nx+ny*ny+nz*nz); flat:=d_sqrt(nx*nx+nz*nz);
            if flat<0.1*size return true,false,0,0;
            if (x-at[0])*nx+(z-at[2])*nz<0 flat= -flat;
            return true,true,nx/flat,nz/flat;
        }
        break;
    }
    if supply_count {
        t,n:=supply_fraction(a,.[b[0]-a[0],b[1]-a[1],b[2]-a[2]]);
        if t<1 return true,n[1]==0,cast(float64)n[0],cast(float64)n[2];
    }
    d:=float64.[cast(float64)b[0]-a[0],cast(float64)b[1]-a[1],cast(float64)b[2]-a[2]];
    index:=walk_panel_hit(.[a[0],a[1],a[2]],d,1);
    if index<0 return false,false,0,0;
    p:=*solid_panels[index];
    if p.roof return true,false,0,0;
    u:=panel_axes(index);
    nx:=cast(float64)u[2]; nz:= -cast(float64)u[0];
    if (x-p.base[0])*nx+(z-p.base[2])*nz<0 { nx= -nx; nz= -nz; }
    return true,true,nx,nz;
}
car_breakable :: (f:*Walk_Face)->bool {
    if !f.owner return false;
    kind:=cover_table.kind[f.owner-1];
    return kind>=3 && kind<=6;
}
