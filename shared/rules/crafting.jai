// game/crafting.lua. Work goes on while jogging and after the inventory
// closes. A sprint ends it. A recipe is checked when it starts and again when it finishes.
CRAFT_TICKS :: 120; SHRED_TICKS :: 60; // one second by the owner's choice of December 26, 2026, 150 before
Craft_Part :: struct { item,count:u32; }
Recipe :: struct { item:u32; parts:[4]Craft_Part; made:u32=1; }
// In the order of the January list, without its satchel. The arrows' parts are
// from a 2018 guide, see the handoff.
RECIPES :: Recipe.[
    .{21,.[.{25,2},.{0,0},.{0,0},.{0,0}],1},.{14,.[.{26,1},.{27,2},.{28,4},.{0,0}],1},.{29,.[.{21,10},.{22,1},.{0,0},.{0,0}],1},
    .{56,.[.{16,1},.{7,5},.{55,5},.{26,1}],5},.{57,.[.{17,1},.{7,5},.{55,5},.{26,1}],5}];
// What an item tears into.
shred_yield :: (item:u32)->Craft_Part {
    if item==11 || item==42 return .{27,2};
    if item==12 || item==31 || item==32 return .{25,4};
    if item==24 || item==33 || item==35 || item==37 return .{25,2}; // the owner asked for masks and hats
    if item==13 return .{28,4};
    return .{0,0};
}
craft_most :: (f:*Fighter,recipe:int)->u32 {
    list:=RECIPES; most:u32=0xffffffff;
    for list[recipe].parts if it.item { n:=inventory_count(f,it.item)/it.count; if n<most most=n; }
    return most;
}
craft_make :: (f:*Fighter,recipe:int)->bool {
    if !craft_most(f,recipe) { inventory_note(f,.INGREDIENTS); return false; }
    before:=f.*; list:=RECIPES; r:=list[recipe];
    for r.parts if it.item inventory_stack(f,it.item,inventory_count(f,it.item)-it.count);
    // Worn armor is never replaced by a crafted spare.
    to:u32; if r.item==14 && f.vest>0 to=TO_PACK;
    if !inventory_give(f,r.item,r.made,0,to=to) { said:=f.notice; f.*=before; f.notice=said; return false; }
    inventory_note(f,.CRAFTED,r.item); return true;
}
// A piece on the ground, in a bag, an open crate or the car, for whoever reaches
// it. The owner asked to tear these up without carrying them first.
SHRED_CAR :: 0xffffffff;
shred_place :: (id:u32,p:*Walker,f:*Fighter,item:u32,from:u32,entry:u32,take:bool)->bool {
    if from==SHRED_CAR {
        if !vehicle_seat(id,net_vehicle) || net_vehicle.damage>=100000 return false;
        for i:0..cast(int)net_cargo.count-1 { e:=*net_cargo.items[i]; if e.id!=entry continue; if e.item!=item return false; if take cargo_spend(e,1); return true; }
        return false;
    }
    if from>=440000 || vehicle_seated(id) return false;
    if from>=200000 {
        if !field_loaded || (net_round.active && net_round.phase<ROUND_LIVE) return false;
        i:=cast(int)field_index[from-200000]-1; if i<0 || !field_available(i) || field_items[i]!=item return false;
        d:=*field_drops[i]; if d.count!=1 || !loot_touch(p,d.x,d.y+loot_height(item)*0.55,d.z) return false;
        if take field_take(i); return true;
    }
    for *d:net_drops if d.id==from {
        i:=it_index; key:=net_drop_items[i]; crate:=key==SUPPLY_ITEM;
        if !loot_near(p,d) || !loot_seen(p,d.x,d.y+loot_height(key)*0.55,d.z) return false;
        if key && !crate { if key!=item || d.count!=1 return false; if take { d.*=.{}; net_drop_items[i]=0; net_drop_condition[i]=0; } return true; }
        if !entry || entry>net_bags.count || (crate && !net_drop_condition[i]) return false;
        e:=*net_bags[entry-1]; if e.bag!=from || e.item!=item || !e.count return false;
        if take bag_spend(f,d,e,1,crate); return true;
    }
    return false;
}
// Entry names a spare. Anything else is worn or on the back. What lies elsewhere
// only needs room for what comes of it.
shred_check :: (f:*Fighter,item:u32,entry:u32,away:=false)->bool {
    y:=shred_yield(item); s:=*f.stash; if !y.item { inventory_note(f,.UNAVAILABLE); return false; }
    load:=inventory_load(f); pack:=s.pack; waist:=s.waist; torn:=s.shredded;
    if away {}
    else if entry {
        if entry>PACK_SLOTS || s.spare[entry-1].item!=item { inventory_note(f,.UNAVAILABLE); return false; }
        load-=inventory_weight(item);
    } else {
        if !inventory_count(f,item) { inventory_note(f,ifx garment(item) then Note.SHREDDED else Note.UNAVAILABLE); return false; }
        if garment(item) torn|=garment_bit(item); else if item==12 || item==13 pack=0; else if item==24 waist=0;
    }
    if load+inventory_weight(y.item)*y.count>inventory_room(pack,waist,torn) { inventory_note(f,.SHRED_SPACE); return false; }
    return true;
}
shred_make :: (id:u32,p:*Walker,f:*Fighter,item:u32,entry:u32,from:u32) {
    if !shred_check(f,item,entry,from!=0) return;
    if from { if !shred_place(id,p,f,item,from,entry,true) { inventory_note(f,.UNAVAILABLE); return; } } // out of reach by now, or somebody else has it
    else if !entry && garment(item) f.stash.shredded|=garment_bit(item);
    else { ok:=inventory_remove(f,item,1,entry); if !ok { inventory_note(f,.SHRED_BUSY); return; } }
    y:=shred_yield(item); inventory_stack(f,y.item,inventory_count(f,y.item)+y.count);
    inventory_note(f,.GAINED,y.item,y.count);
}
// Every tick of a living player, before anything else touches the inventory.
work_step :: (id:u32,p:*Walker,f:*Fighter,c:Loot_Command,fast:bool) {
    if fast && f.work_left { inventory_note(f,.CANCELLED,ifx f.work_recipe then cast(u32)0 else 1); f.work_left=0; f.work_recipe=0; f.work_count=0; f.work_item=0; f.work_entry=0; f.work_from=0; return; }
    if fast && (c.op==CRAFT_OP || c.op==SHRED_OP) { inventory_note(f,.CANCELLED,ifx c.op==CRAFT_OP then cast(u32)0 else 1); return; }
    if c.op==HALT_OP && f.work_left && f.work_recipe { f.work_left=0; f.work_recipe=0; f.work_count=0; inventory_note(f,.CANCELLED); return; }
    if c.op==CRAFT_OP || c.op==SHRED_OP {
        if f.work_left || f.heal_ticks { inventory_note(f,.BUSY); return; }
        if c.op==CRAFT_OP {
            if c.item<1 || c.item>RECIPES.count || !c.entry return;
            if craft_most(f,cast(int)c.item-1)<c.entry { inventory_note(f,.INGREDIENTS); return; }
            f.work_recipe=c.item; f.work_count=c.entry; f.work_item=0; f.work_left=CRAFT_TICKS;
        } else {
            from:=ifx c.quantity==1 then cast(u32)SHRED_CAR else c.take;
            if from && !shred_place(id,p,f,c.item,from,c.entry,false) { inventory_note(f,.UNAVAILABLE); return; }
            if !shred_check(f,c.item,c.entry,from!=0) return;
            f.work_recipe=0; f.work_count=0; f.work_item=c.item; f.work_entry=c.entry; f.work_from=from; f.work_left=SHRED_TICKS;
        }
    }
    if !f.work_left return;
    f.work_left-=1; if f.work_left return;
    if f.work_recipe {
        if craft_make(f,cast(int)f.work_recipe-1) && f.work_count>1 { f.work_count-=1; f.work_left=CRAFT_TICKS; return; }
        f.work_count=0; f.work_recipe=0;
    } else { shred_make(id,p,f,f.work_item,f.work_entry,f.work_from); f.work_item=0; f.work_entry=0; f.work_from=0; }
}
