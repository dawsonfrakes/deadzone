// The supply drop: the grounded crate, its three second search, and the
// clock both C-130 passes and all seven bombs share. Port of
// game/supply.lua and the deliveries in roundstate.lua and roundserver.lua.
SUPPLY_ITEM :: 23;
SUPPLY_APPROACH :: 600; SUPPLY_DESCENT :: 7200; SUPPLY_INTERVAL :: 25200; SUPPLY_BOMBS :: 7;
SUPPLY_TOUCH :: SUPPLY_APPROACH+SUPPLY_DESCENT;
SUPPLY_FIRST :: 180*60;
SUPPLY_ACCESS :: 180;
// Half width, height and half depth. Axis aligned, origin under the crate.
SUPPLY_X :: 0.4865; SUPPLY_Y :: 0.5848; SUPPLY_Z :: 0.7914;
supply_impact :: (i:int)->int { return SUPPLY_TOUCH+600+i*12; }
SUPPLY_OVER :: SUPPLY_TOUCH+600+(SUPPLY_BOMBS-1)*12+480;
// Offset of bomb i, from zero, along the second pass.
supply_bomb :: (i:int)->float,float { x:float=2; if i%2==0 x= -2; return x,cast(float)(i-3)*9; }
// Height and distance along the pass while a plane is in the air.
supply_plane :: (age:float64)->bool,float,float {
    t:=age/60;
    if t<24 return true,205,cast(float)((t-10)*44);
    if t>123 return true,180,cast(float)((t-134.6)*90);
    return false,0,0;
}

supply_crates:[8]V3; supply_ids:[8]u32; supply_count:int;
supply_gone:[8]V3; supply_gone_count:int; // recently emptied, still underfoot
// Call after any change to the drops.
supply_index :: () {
    before:=supply_ids; places:=supply_crates; had:=supply_count;
    supply_count=0;
    for *d:net_drops if d.id && net_drop_items[it_index]==SUPPLY_ITEM && supply_count<supply_crates.count {
        supply_crates[supply_count]=.[d.x,d.y,d.z]; supply_ids[supply_count]=d.id; supply_count+=1;
    }
    for i:0..had-1 {
        kept:=false; for j:0..supply_count-1 if supply_ids[j]==before[i] { kept=true; break; }
        if !kept { supply_gone[supply_gone_count%supply_gone.count]=places[i]; supply_gone_count+=1; }
    }
}
supply_over :: (b:V3,x:float64,z:float64,r:float64)->bool {
    dx:=x-b[0]; dz:=z-b[2];
    return dx<SUPPLY_X+r && dx> -SUPPLY_X-r && dz<SUPPLY_Z+r && dz> -SUPPLY_Z-r;
}
supply_lid :: (x:float64,z:float64,r:float64)->float64 {
    for i:0..supply_count-1 if supply_over(supply_crates[i],x,z,r) return cast(float64)supply_crates[i][1]+SUPPLY_Y;
    return WALK_NONE;
}
// Someone stands still where a crate or its lid just changed.
supply_shifted :: (x:float64,z:float64,h:float64)->bool {
    n:=supply_gone_count; if n>supply_gone.count n=supply_gone.count;
    for i:0..n-1 { d:=cast(float64)supply_gone[i][1]+SUPPLY_Y-h; if d<0.01 && d> -0.01 && supply_over(supply_gone[i],x,z,WALK_RADIUS) return true; }
    return false;
}
supply_fraction :: (from:V3,d:V3)->float,V3 {
    best:float=1; normal:V3;
    half:=float.[SUPPLY_X,SUPPLY_Y*0.5,SUPPLY_Z];
    for i:0..supply_count-1 {
        lo:float; hi:=best; axis:= -1; hit:=true;
        for k:0..2 {
            o:=from[k]-supply_crates[i][k]; if k==1 o-=half[1];
            if walk_abs(d[k])<0.00000001 { if walk_abs(o)>half[k] { hit=false; break; } continue; }
            a:=(-half[k]-o)/d[k]; b:=(half[k]-o)/d[k]; if a>b { t:=a; a=b; b=t; }
            if a>lo || axis<0 && a>=lo { lo=a; axis=k; }
            if b<hi hi=b;
            if lo>hi { hit=false; break; }
        }
        if !hit || lo>=best continue;
        best=lo; normal=.[0,1,0];
        if axis>=0 { normal=.[0,0,0]; normal[axis]=1; if d[axis]>0 normal[axis]= -1; }
    }
    return best,normal;
}

// The first search unlocks a crate for everybody, for good. The owner asked for
// that. The condition of its drop, which every client has, says so.
supply_opened :: (id:u32)->bool {
    for d:net_drops if d.id==id return id && net_drop_items[it_index]==SUPPLY_ITEM && net_drop_condition[it_index]!=0;
    return false;
}
// F on a crate, or a click on it in the inventory, starts the search. One that
// is unlocked opens at once.
supply_search :: (p:*Walker,f:*Fighter,id:u32) {
    if f.crate==id || f.heal_ticks || p.y!=0 return;
    f.crate=id; f.crate_ticks=ifx supply_opened(id) then cast(u32)0 else SUPPLY_ACCESS; f.start_x=p.x; f.start_z=p.z;
}
supply_access :: (id:u32,p:*Walker,f:*Fighter,item:Loot_Command,m:Motion_Input,a:Game_Actions) {
    if !f.crate return;
    if f.hp<=0 || item.op==10 || vehicle_seated(id) || p.roll || p.y!=0 || f.throw_tick || f.heal_ticks ||
       a.trigger || a.bandage || a.kit || m.jump { f.crate=0; f.crate_ticks=0; return; }
    // The owner asked for the freedom of a medkit: a step or two at a walk is
    // fine, and running or going farther ends the search. If somebody else is
    // done first, this search is over too.
    if f.crate_ticks && supply_opened(f.crate) f.crate_ticks=0;
    if f.crate_ticks { dx:=p.x-f.start_x; dz:=p.z-f.start_z; if walk_fast(p) || dx*dx+dz*dz>1 { f.crate=0; f.crate_ticks=0; return; } }
    supply_wait(p,f);
}
