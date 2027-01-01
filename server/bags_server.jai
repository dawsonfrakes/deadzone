// Bags: what only the server does with them.

bag_place :: (p:*Walker)->Frag_Drop {
    ground:=net_floor(p.x,p.z,p.ground);
    radii:[3]float=.[0.85,1.55,2.25];
    for r:radii for i:1..8 {
        a:=p.yaw+cast(float)i*cast(float)0.7853981634;
        x:=p.x-r*car_sin(a); z:=p.z-r*car_cos(a);
        y:=net_floor(x,z,ground);
        if walk_abs(y-ground)>0.4 || covered(.[p.x,ground+0.7,p.z],.[x-p.x,y+0.404*0.55-ground-0.7,z-p.z]) continue;
        free:=true;
        for *q:server_peers if q.session && q.fighter.hp>0 {
            dx:=x-q.player.x; dz:=z-q.player.z;
            if dx*dx+dz*dz<0.55*0.55 && walk_abs(y-q.player.ground)<1.8 { free=false; break; }
        }
        for *d:net_drops if d.id {
            dx:=x-d.x; dz:=z-d.z;
            if dx*dx+dz*dz<0.55*0.55 && walk_abs(y-d.y)<0.6 { free=false; break; }
        }
        if free return .{x,y+0.003,z,p.yaw,0,0};
    }
    return .{p.x,ground+0.003,p.z,p.yaw,0,0};
}
BAG_PENDING :: 72;
bag_wreck:[NET_SLOTS]u16; // the exploding car a player was thrown from this tick
bag_pending:[160]Bag_Slot;
// Everything a dead player leaves behind. Reads the inventory only.
bag_collect :: (f:*Fighter)->int {
    used:=0;
    for k:1..59 {
        item:=cast(u32)k;
        if inventory_weapon(item) && !net_match.elimination continue;
        n:=inventory_count(f,item);
        cal:=gun_caliber(item);
        if cal { n+=f.magazine[cal-1]; for f.cells if it==gun_items[cal-1] && f.cell_rounds[it_index]>0 n+=cast(u32)f.cell_rounds[it_index]; }
        if !n continue;
        if inventory_shoe(item) || garment(item) continue; // the dead keep their clothes on
        if inventory_weapon(item) {
            for f.cells if it==item { bag_pending[used]=.{0,item,1,inventory_finish(f,item,f.cell_look[it_index])}; used+=1; }
            continue;
        }
        bag_pending[used]=.{0,item,n,inventory_condition(f,item)}; used+=1;
    }
    for e:f.stash.spare if e.item {
        bag_pending[used]=.{0,e.item,1,e.condition%1000+inventory_finish(f,e.item,e.condition-e.condition%1000)}; used+=1;
    }
    return used;
}
bag_empty :: (f:*Fighter) {
    worn:=f.stash; f.stash=.{}; f.stash.own=worn.own; f.stash.shredded=worn.shredded; f.stash.cloth=worn.cloth; f.stash.feet=worn.feet; f.stash.feet_finish=worn.feet_finish;
    f.cells=.[0,0,0]; f.cell_rounds=.[-1,-1,-1]; f.switch_queue=0;
    for *f.magazine it.*=0; for *f.reserve it.*=0;
    f.frags=0; f.bandages=0; f.kits=0; f.helmet=0; f.helmet_hits=0;
    f.vest=0; f.frag_equipped=false; f.holstered=true;
    gun_drop_reload(f); f.heal_ticks=0;
}
// The first pending items become one bag, or nothing changes.
bag_publish :: (place:Frag_Drop,used:int)->bool {
    slot:= -1;
    for d:net_drops if !d.id { slot=it_index; break; }
    if slot<0 return false;
    available:=0; for e:net_bags if !e.bag { available+=1; if available>=used break; }
    if available<used return false;
    id:=loot_id(); d:=place; d.count=cast(u32)used; d.id=id;
    net_drops[slot]=d; net_drop_items[slot]=0; net_drop_condition[slot]=0;
    next:=0;
    for *e:net_bags if !e.bag {
        e.*=bag_pending[next]; e.bag=id; next+=1;
        if next==used break;
    }
    return true;
}
// On foot a bag appears. In a car the loot joins the interior, where the
// next rider finds it.
bag_drop :: (index:int,p:*Walker,f:*Fighter) {
    used:=bag_collect(f); if !used return;
    ride:=cast(int)net_rides[index+1].car; if !ride ride=cast(int)bag_wreck[index];
    if ride { kept:[]Bag_Slot; kept.data=bag_pending.data; kept.count=used; used=cargo_absorb(*fleet_cargo[ride],kept); }
    if !used || bag_publish(bag_place(p),used) bag_empty(f);
}
// A destroyed car gives up its interior beside the wreck.
bag_burst :: () {
    for *w:bag_wreck w.*=0;
    for i:0..fleet_count-1 {
        c:=*net_vehicles[fleet_ids[i]]; inside:=*fleet_cargo[c.id];
        if c.damage<100000 || !inside.count continue;
        used:=0;
        for *e:inside.items { if it_index>=cast(int)inside.count break; bag_pending[used]=.{0,e.item,e.count,e.condition}; used+=1; }
        if bag_publish(bag_beside(c),used) { inside.count=0; for *e:inside.items e.*=.{}; }
    }
}
bag_beside :: (c:*Vehicle_Frame)->Frag_Drop {
    net_patch=fleet_patch(c); walk_visit(net_patch,c.x,c.z,c.y);
    k:=*car_kinds[c.kind]; a:=c.angle; best:Frag_Drop; best.id=0;
    // Both sides, then the ends, a step clear of the hull.
    for turn:0..7 {
        side:=turn%4; out:float=0.55+0.6*cast(float)(turn/4);
        u:float; v:float;
        if side==0 u=cast(float)k.width+out; else if side==1 u= -cast(float)k.width-out;
        else if side==2 v=cast(float)k.length+out; else v= -cast(float)k.length-out;
        x:=c.x+u*car_cos(a)+v*car_sin(a); z:=c.z-u*car_sin(a)+v*car_cos(a);
        y:=net_floor(x,z,c.y); drop:Frag_Drop=.{x,y+0.003,z,a,0,0};
        if !turn best=drop;
        if walk_abs(y-c.y)>0.8 || covered(.[c.x,c.y+1.9,c.z],.[x-c.x,y+0.25-c.y-1.9,z-c.z]) continue;
        free:=true;
        for *d:net_drops if d.id && car_square(x-d.x)+car_square(z-d.z)<0.55*0.55 && walk_abs(y-d.y)<0.6 { free=false; break; }
        if free return drop;
    }
    return best;
}
