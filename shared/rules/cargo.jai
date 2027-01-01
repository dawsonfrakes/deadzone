// inventory.transferCargo uses chassis-local IDs, never display positions.
Cargo_Item :: struct { id,item,count,condition:u32; }
Cargo_State :: struct {
    count,seq,parts:u32;
    items:[160]Cargo_Item;
}
CARGO_HAND :: 20; // what players may put in. The rest is room for riders who die inside
// One interior per vehicle. net_cargo follows net_vehicle.
fleet_cargo:[VEHICLES]Cargo_State;
net_cargo:*Cargo_State;
cargo_select :: (id:int) { net_cargo=*fleet_cargo[id]; }
CAP_CARGO_STACK :: 9999;
HOTWIRE_TICKS :: 420;
REFUEL_TICKS :: 180;

// Before a match nobody needs a key, and the cars of the Fort hold none.
fort_car :: (c:*Vehicle_Frame)->bool { return net_round.active!=0 && !net_round.training && (net_round.phase==ROUND_QUEUE || net_round.phase==ROUND_FORT) && c.id>=1 && c.id<=CAR_LOOSE; }
cargo_keyed :: (c:*Vehicle_Frame,f:*Fighter)->bool {
    // Standalone driving fixtures have no round inventory.
    if fort_car(c) return true;
    if !f || cargo_stack(49) || inventory_count(f,49)>0 return true;
    return rider_keyed(c);
}
cargo_ignition :: (c:*Vehicle_Frame,id:u32,f:*Fighter,pedal:bool,engine:bool) {
    if c.tank<=0 { c.engine_off=1; c.hotwire=0; return; }
    if c.hotwire {
        if f && f.heal_ticks c.hotwire=HOTWIRE_TICKS;
        else {
            c.hotwire-=1;
            if !c.hotwire { c.engine_off=0; c.starter=id; }
        }
        return;
    }
    if !c.engine_off {
        if c.starter!=id && f {
            // Refilling an empty tank wakes the motor before a key check.
            if on_server() {
                if cargo_keyed(c,f) c.starter=id;
                else c.engine_off=1;
            }
        } else if engine {
            c.engine_off=1;
            if pedal c.engine_off=2;
        }
        return;
    }
    if !pedal c.engine_off=1;
    if !(pedal && c.engine_off==1) && !engine return;
    if cargo_keyed(c,f) { c.engine_off=0; c.starter=id; }
    else if pedal && c.engine_off==1 {
        // Only the server can check keys in other occupants' inventories.
        if on_server() c.hotwire=HOTWIRE_TICKS;
    }
}
cargo_stopped :: (c:*Vehicle_Frame)->bool {
    return !c.speed && !c.lateral && !c.air;
}
cargo_stop_refuel :: (c:*Vehicle_Frame) {
    c.refueler=0; c.refuel_ticks=0; c.refuel_stored=false;
}
cargo_refuel :: (id:u32,f:*Fighter,interior:bool) {
    c:=net_vehicle;
    if c.refuel_ticks || c.tank>=10000 || !cargo_stopped(c) return;
    carried:=inventory_count(f,20);
    stored:=(interior || !carried) && cargo_stack(20)!=null;
    if !stored && !carried return;
    c.refuel_stored=stored; c.refueler=id; c.refuel_ticks=REFUEL_TICKS;
}
cargo_refuel_tick :: (c:*Vehicle_Frame,id:u32,f:*Fighter,stopped:bool) {
    if !stopped || !cargo_stopped(c) { cargo_stop_refuel(c); return; }
    if c.refueler!=id return;
    if !f || f.heal_ticks || f.hp<=0 { cargo_stop_refuel(c); return; }
    c.refuel_ticks-=1;
    if c.refuel_ticks return;
    stored:=c.refuel_stored;
    cargo_stop_refuel(c);
    if c.tank>=10000 return;
    if stored {
        e:=cargo_stack(20);
        if !e return;
        cargo_spend(e,1);
    } else {
        ok,condition:=inventory_remove(f,20,1);
        if !ok return;
    }
    if c.tank==0 c.engine_off=0;
    if c.kind==CAR_ATV c.tank+=5000; else c.tank+=2500;
    if c.tank>10000 c.tank=10000;
}

cargo_reset :: () {
    net_cargo.*=.{};
    net_cargo.count=2; net_cargo.seq=2; net_cargo.parts=15;
    net_cargo.items[0]=.{1,49,1,0};
    net_cargo.items[1]=.{2,20,1,0};
}
cargo_part :: (item:u32)->u32 {
    if item<38 || item>41 return 0;
    return cast(u32)1<<(item-38);
}
cargo_stack :: (item:u32,n:u32=0)->*Cargo_Item {
    for i:0..cast(int)net_cargo.count-1 {
        e:=*net_cargo.items[i];
        if e.item==item && e.count<=CAP_CARGO_STACK-n return e;
    }
    return null;
}
cargo_spend :: (e:*Cargo_Item,n:u32) {
    e.count-=n;
    if e.count return;
    net_cargo.count-=1;
    for i:e-net_cargo.items.data..cast(int)net_cargo.count-1 net_cargo.items[i]=net_cargo.items[i+1];
    net_cargo.items[net_cargo.count]=.{};
}
// The belongings of someone who died in this car. Items that find no room go
// back to the caller.
cargo_absorb :: (c:*Cargo_State,items:[]Bag_Slot)->int {
    left:=0;
    for items {
        done:=false;
        if !inventory_gear(it.item) for *e:c.items { if it_index>=cast(int)c.count break; if e.item==it.item && e.count+it.count<=CAP_CARGO_STACK { e.count+=it.count; done=true; break; } }
        if !done && c.count<c.items.count && c.seq!=0xffffffff {
            c.seq+=1; c.items[c.count]=.{c.seq,it.item,it.count,it.condition}; c.count+=1; done=true;
        }
        if !done { items[left]=it; left+=1; }
    }
    return left;
}
cargo_step :: (id:u32,f:*Fighter,item:Loot_Command) {
    if !vehicle_seat(id,net_vehicle) || net_vehicle.damage>=100000 || f.hp<=0 ||
       f.heal_ticks || net_vehicle.refueler==id || f.work_left return;
    key:=item.item;
    if item.op==6 {
        if key==20 && (item.quantity==21 || item.quantity==1) cargo_refuel(id,f,item.quantity==21);
        return;
    }
    if item.op==4 {
        n:=item.quantity;
        if !item.entry || !n return;
        for i:0..cast(int)net_cargo.count-1 {
            e:=*net_cargo.items[i];
            if e.id!=item.entry continue;
            if n>e.count || (key && e.item!=key) return;
            if item.take && armor(e.item) {
                if n==1 && inventory_give(f,e.item,1,e.condition,true) cargo_spend(e,1); // straight onto the body
            } else if net_match.elimination && item.drop!=TO_PACK && (inventory_weapon(e.item) || (grenade(e.item) && item.drop)) {
                // As off the ground: into the slot asked for, else a free one, else the pack.
                if item.drop>3 || (inventory_weapon(e.item) && n!=1) || !inventory_give(f,e.item,n,e.condition,to=item.drop) return;
                old:=inventory_traded; inventory_traded=.{};
                if old.item && n==e.count { e.item=old.item; e.condition=old.condition; e.count=1; net_cargo.seq+=1; e.id=net_cargo.seq; } // no room in the pack: it takes the new one's place
                else cargo_spend(e,n);
            } else if inventory_weapon(e.item) || (net_match.elimination && inventory_gear(e.item)) {
                if n==1 && inventory_store(f,e.item,e.condition) cargo_spend(e,1);
            } else { to:u32; if grenade(e.item) to=TO_PACK; if inventory_give(f,e.item,n,e.condition,to=to) cargo_spend(e,n); }
            return;
        }
        return;
    }
    if !key || key>59 || key==23 return;
    n:=item.drop;
    if item.op==5 {
        part:=cargo_part(key);
        // Mounted parts stay mounted. An empty place still takes one.
        if !part || item.quantity!=2 || net_cargo.parts&part return;
        // The first loose component inside the car takes precedence.
        e:=cargo_stack(key);
        if e cargo_spend(e,1);
        else {
            ok,condition:=inventory_remove(f,key,1);
            if !ok return;
        }
        net_cargo.parts|=part;
        return;
    } else if item.op!=3 return;
    if !n || n>CAP_CARGO_STACK return;
    merge:*Cargo_Item;
    if inventory_gear(key) { if n!=1 return; }
    else merge=cargo_stack(key,n);
    // Reject full-grid transfers before changing either inventory.
    if !merge && (net_cargo.count>=CARGO_HAND || net_cargo.seq==0xffffffff) return;
    condition:u32;
    ok:bool;
    ok,condition=inventory_remove(f,key,n,item.entry,item.quantity);
    if !ok return;
    if merge merge.count+=n;
    else {
        net_cargo.seq+=1;
        net_cargo.items[net_cargo.count]=.{net_cargo.seq,key,n,condition};
        net_cargo.count+=1;
    }
}
