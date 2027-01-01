Frag_Drop :: struct { x,y,z,yaw:float; id,count:u32; }
Loot_Event :: struct { x,y,z:float; owner,kind,tick:u32; }
Loot_Command :: struct { take,quantity,drop,item,entry,op:u32; }
NET_DROPS :: 512; // each death leaves one
net_drop_items,net_drop_condition:[NET_DROPS]u32;
net_loot_items:[32]u32;
net_drops:[NET_DROPS]Frag_Drop;
net_loot_events:[32]Loot_Event;
net_loot_count,net_loot_initial,net_drop_id:u32;
net_item:Loot_Command;
net_items:[NET_WINDOW]Loot_Command;

// Only server events drive sound. Replaying inputs reconstructs the
// predicted ground inventory without repeating presentation effects.
loot_emit :: (kind:u32,id:u32,x:float,y:float,z:float,item:u32=16) {
    if on_server() {
        net_loot_items[net_loot_count%32]=item;
        net_loot_events[net_loot_count%32]=.{x,y,z,id,kind,server_clock};
        net_loot_count+=1;
    }
}
loot_reach :: (p:*Walker,x:float,y:float,z:float)->bool {
    hand:=p.ground+p.y+1.5-0.56*p.crouch-1.2*p.flat;
    dx:=x-p.x; dy:=y-hand; dz:=z-p.z;
    return dx*dx+dy*dy+dz*dz<=HAND_REACH*HAND_REACH;
}
// The client and server share this answer, so a predicted pickup is never
// taken back. The hand or waist must see the middle or top of the item.
// Both start on the body's own axis, so a wall still hides what is behind it.
loot_seen :: (p:*Walker,x:float,y:float,z:float)->bool {
    base:=p.ground+p.y; hand:=base+1.5-0.56*p.crouch-1.2*p.flat;
    starts:[2]float=.[hand,hand-0.6]; if starts[1]<base+0.25 starts[1]=base+0.25;
    lifts:[2]float=.[0,0.12];
    for from:starts for lift:lifts if !covered(.[p.x,from,p.z],.[x-p.x,y+lift-from,z-p.z]) return true;
    return false;
}
loot_touch :: (p:*Walker,x:float,y:float,z:float)->bool {
    return loot_reach(p,x,y,z) && loot_seen(p,x,y,z);
}
loot_near :: (p:*Walker,b:*Frag_Drop)->bool {
    if !b.id || b.id==0xffffffff return false;
    index:=b-net_drops.data;
    if index<0 || index>=net_drops.count return false;
    return loot_reach(p,b.x,b.y+loot_height(net_drop_items[index])*0.55,b.z);
}
loot_spot :: (p:*Walker,n:u32)->Frag_Drop {
    sn:=car_sin(p.yaw); cs:=car_cos(p.yaw);
    depths:[3]float=.[1,0.6,1.4]; sides:[5]float=.[0,-0.45,0.45,-0.9,0.9];
    fallback:Frag_Drop;
    for depth:depths for side:sides {
        x:=p.x-depth*sn+side*cs; z:=p.z-depth*cs-side*sn;
        y:=net_floor(x,z,p.ground);
        if !loot_touch(p,x,y+0.2,z) continue;
        candidate:Frag_Drop=.{x,y+0.003,z,p.yaw,0xffffffff,n};
        if !fallback.id fallback=candidate;
        clear:=true;
        for *b:net_drops if b.id {
            dx:=x-b.x; dz:=z-b.z;
            if dx*dx+dz*dz<0.4*0.4 && walk_abs(y-b.y)<0.5 { clear=false; break; }
        }
        if clear {
            nearby:[128]u32;
            count:=field_query(x,z,0.4,nearby.data,nearby.count);
            for j:0..count-1 {
                b:=field_drops[nearby[j]];
                dx:=x-b.x; dz:=z-b.z;
                if dx*dx+dz*dz<0.16 && walk_abs(y-b.y)<0.5 { clear=false; break; }
            }
        }
        if clear return candidate;
    }
    return fallback;
}
loot_aim :: (p:*Walker)->u32 {
    x,y,z:=walk_camera(p);
    look:=walk_look(p); vx:=look[0]; vy:=look[1]; vz:=look[2];
    score:float=0.23*0.23; target:u32;
    field_nearby(p);
    for j:0..field_near_count+net_drops.count-1 {
        b:*Frag_Drop; item:u32;
        if j<field_near_count {
            k:=field_near[j]; b=*field_drops[k]; item=field_items[k];
        } else {
            k:=j-field_near_count; b=*net_drops[k]; item=net_drop_items[k];
            if !loot_near(p,b) continue;
        }
        dx:=b.x-x; dy:=b.y+loot_height(item)*0.55-y; dz:=b.z-z;
        depth:=dx*vx+dy*vy+dz*vz;
        error:=dx*dx+dy*dy+dz*dz-depth*depth;
        if depth>0 && error<score && loot_seen(p,b.x,b.y+loot_height(item)*0.55,b.z) { score=error; target=b.id; }
    }
    return target;
}
// Ids of the field's own loot begin at 200000. A server that runs for weeks
// comes around to numbers that were free again long ago.
loot_id :: ()->u32 {
    while true {
        net_drop_id=net_drop_id%199998+1; used:=false;
        for *d:net_drops if d.id==net_drop_id { used=true; break; }
        if !used return net_drop_id;
    }
    return 0;
}
loot_free :: ()->int {
    for d:net_drops if !d.id return it_index;
    return -1;
}
loot_publish :: (slot:int,drop:Frag_Drop,key:u32,condition:u32) {
    d:=drop;
    if on_server() d.id=loot_id();
    else d.id=0xffffffff; // predicted copies wait for an authoritative ID
    net_drops[slot]=d; net_drop_items[slot]=key; net_drop_condition[slot]=condition;
}
loot_step :: (id:u32,p:*Walker,f:*Fighter,item:Loot_Command,m:Motion_Input,a:*Game_Actions,v:*Vehicle_Action) {
    if f.hp<=0 || p.roll || f.throw_tick || vehicle_seated(id) || item.op>1 return;
    target:=item.take;
    if item.drop || item.take {
        if p.y>0 && !(item.take && armor(item.item)) return;
        if !item.take {
            if item.op==1 && !item.entry return;
            key:=item.item; if !key key=16;
            slot:=loot_free(); if slot<0 return;
            spot:=loot_spot(p,item.drop); if !spot.id { inventory_note(f,.NO_ROOM); return; }
            entry,cell:u32; if item.op==1 entry=item.entry; else cell=item.entry;
            before:=f.*; ok,condition:=inventory_remove(f,key,item.drop,entry,cell,true);
            rounds:=inventory_overflow; beside:Frag_Drop;
            if ok && rounds.item {
                net_drops[slot]=spot; second:=loot_free(); if second>=0 beside=loot_spot(p,rounds.condition); net_drops[slot]=.{};
                ok=second>=0 && beside.id!=0; if ok loot_publish(second,beside,rounds.item,0); else f.*=before;
            }
            if !ok { inventory_note(f,.NO_DROP); return; }
            loot_publish(slot,spot,key,condition);
            loot_emit(1,id,spot.x,spot.y,spot.z,key);
            return;
        }
    } else if a.interact {
        look:=walk_glance(p,m);
        target=loot_aim(*look);
    }
    if !target || target>=440000 || item.op return;
    field:=target>=200000;
    key,condition:u32;
    index:=-1;
    b:Frag_Drop;
    if field {
        if !net_match.elimination || !field_loaded || (net_round.active && net_round.phase<ROUND_LIVE) return;
        index=cast(int)field_index[target-200000]-1;
        if index<0 || !field_available(index) return;
        b=field_drops[index]; key=field_items[index];
        if !loot_touch(p,b.x,b.y+loot_height(key)*0.55,b.z) return;
    } else {
        for *d:net_drops if d.id==target && loot_near(p,d) && loot_seen(p,d.x,d.y+loot_height(net_drop_items[it_index])*0.55,d.z) { index=it_index; break; }
        if index<0 return;
        b=net_drops[index]; key=net_drop_items[index]; condition=net_drop_condition[index];
        if key==SUPPLY_ITEM && !item.entry { supply_search(p,f,b.id); a.interact=false; v.interact=false; return; }
        if !key || key==SUPPLY_ITEM {
            bag_take(p,f,id,index,item.entry,item.quantity,item.drop);
            a.interact=false; v.interact=false;
            return;
        }
    }
    if item.item && item.item!=key return;
    n:=b.count;
    if item.quantity && item.quantity<n n=item.quantity;
    n=inventory_fits(f,key,n);
    if !n { inventory_note(f,.SPACE); return; }
    // Retire the old ID even for partial transfers. Reserve a remainder
    // slot before mutating the inventory so exhaustion loses no items.
    remainder:=index;
    if n<b.count {
        if field remainder=loot_free();
        if remainder<0 return;
    }
    before:=f.*; if !inventory_give(f,key,n,condition,to=item.drop) return;
    // What was traded for map loot needs a slot of its own among the drops.
    if field && inventory_traded.item { remainder=loot_free(); if remainder<0 { f.*=before; inventory_traded=.{}; return; } }
    inventory_note(f,.GOT,key,n);
    traded:=inventory_traded; inventory_traded=.{};
    if field field_take(index);
    else {
        net_drops[index]=.{}; net_drop_items[index]=0; net_drop_condition[index]=0;
    }
    b.count-=n;
    if b.count loot_publish(remainder,b,key,condition);
    // A traded piece lies where the new one was.
    if traded.item { b.count=1; loot_publish(remainder,b,traded.item,traded.condition); }
    loot_emit(2,id,b.x,b.y,b.z,key);
    a.interact=false; v.interact=false;
}
