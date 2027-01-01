// Item IDs and bulk follow game/ammo.lua and game/inventory.lua. The
// fighter retains the live magazine, treatment and damage state. Inventory
// operations update those same fields so a replay cannot duplicate a stack.
// Loot_Command.op. Where an operation names a cell, 0 means the first copy.
//  0 take, with drop as the wanted place, or drop, with entry as the cell
//  1 drop a spare, 2 equip a spare in cell quantity, 3 and 4 to and from a car
//  7 store, 8 unload and 9 hold, with entry as the cell. 9 also puts a grenade
//  in cell quantity and chooses arrows.
WARD_OP :: 12;  // item is the slot and entry the finish
CELL_OP :: 13;  // trade cells item and entry
CRAFT_OP :: 14; // recipe item, entry times
SHRED_OP :: 15; // item, or the spare entry. With take it lies there, entry is its row in a bag. With quantity 1 entry is a row of the car
HALT_OP :: 16;  // leave the rest of a batch
GEL_OP :: 17;   // use procoagulant
MED_OP :: 18;   // medicine item, entry 1 to carry it and 0 to equip it
INSPECT_OP :: 20;
GLASSES_OP :: 21;
SPECTATE_OP :: 24; // the dead ask for their next teammate
REPORT_OP :: 22; // point and report whoever is in sight
SKIN_OP :: 19;  // the holder's own finish on item, the spare entry or cell quantity
TO_PACK :: 4;   // a place for inventory_give, after cells 1 to 3
TO_BODY :: 5;   // on instead of the worn piece, which stays where the new one was
Note :: enum u32 { NONE; SPACE; UNAVAILABLE; BUSY; INGREDIENTS; SHREDDED; SHRED_SPACE; SHRED_BUSY; CANCELLED; NO_EQUIP; PICK_SLOT;
    NO_DROP; NO_STORE; NO_UNLOAD; EMPTY; WORN; GUN_SLOT; NO_SWAP; NO_TRANSFER; CAR_FULL; NO_PART; NO_ROOM; CRAFTED; GAINED; GOT; REPORTED; NO_REPORT; }
PACK_SLOTS :: 24;
// Guns and worn things the pack can hold. The admin backpack of Training holds more.
pack_slots :: ()->int { return ifx net_round.training then PACK_SLOTS else 12; }
Stored_Item :: struct { item,condition:u32; }
Inventory :: struct {
    counts:[60]u16;
    spare:[PACK_SLOTS]Stored_Item;
    head:u32=11;
    vest_kind,pack,waist,ghillie:u32;
    helmet_finish,vest_finish,pack_finish:u32;
    feet:u32=59; // the pair being worn, 0 for bare feet. Everyone spawns in sneakers
    feet_finish:u32;
    shredded:u32;    // clothes taken off or torn up, by garment_bit. Shoes use feet
    stored_meds:u32; // 1 bandages and 2 kits that stay out of the quick slots
    cloth:[8]u16;    // finishes that came with the clothes, 0 for this player's own
    own:[WARD_SLOTS]u16; // this player's finishes by wardrobe slot, 0 for the starter
}
// The wardrobe slot that paints an item, as in skins.lua. 0 has none.
// What the body wears, for the picture of it.
look_of :: (f:*Fighter)->Look {
    l:Look; s:=*f.stash; l.style=s.own; l.worn=0; l.shredded=s.shredded;
    for s.cloth if it l.style[item_looks[31+it_index]]=it;
    put :: (l:*Look,slot:u32,finish:u32) { l.worn|=cast(u32)1<<slot; if finish>=1000 l.style[slot]=cast(u16)(finish/1000); }
    if f.helmet { slot:u32=4; if s.head==42 slot=28; put(*l,slot,s.helmet_finish); }
    if f.vest>0 && s.vest_kind put(*l,5+s.vest_kind,s.vest_finish);
    if s.pack put(*l,18+s.pack,s.pack_finish);
    if s.ghillie l.worn|=1<<22;
    if s.feet==34 put(*l,31,s.feet_finish); if s.feet==58 put(*l,29,s.feet_finish); if s.feet==59 put(*l,30,s.feet_finish);
    return l;
}
item_looks:[60]u8=.[0,1,5,13,14,15,0,0,0,0,0,4,19,20,6,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,22,
    2,3,17,31,18,21,9,0,0,0,0,28,23,24,25,0,0,0,0,0,0,26,27,MACHETE_SLOT,0,0,0,29,30];
// Thousands of a condition name a finish. An unmarked item shows its holder's
// own, and keeps that once it leaves them.
// There are no finishes yet, so a choice is always 0.
inventory_finish :: (f:*Fighter,item:u32,finish:u32)->u32 {
    if finish return finish;
    slot:=item_looks[item]; if !slot return 0;
    own:=f.stash.own[slot]; 
    return 1000*cast(u32)own;
}
// Clothes other than shoes, which are the items 58 and 59 as well as 34.
garment :: (item:u32)->bool { return item>=31 && item<=37 && item!=34; }
garment_bit :: (item:u32)->u32 { return cast(u32)1<<(item-31); }
garment_finish :: (f:*Fighter,item:u32)->u32 { return inventory_finish(f,item,1000*cast(u32)f.stash.cloth[item-31]); }
garment_worn :: (f:*Fighter,item:u32)->bool {
    if !net_match.elimination || f.stash.shredded&garment_bit(item) return false;
    look:=garment_finish(f,item)/1000;
    if item==37 return look!=LOOK_NO_HAT;
    return (item!=33 && item!=35 && item!=36) || look>1; // the first of these is none
}
inventory_note :: (f:*Fighter,what:Note,item:u32=0,n:u32=0) {
    f.notice=(((f.notice>>28)+1)<<28)|((cast(u32)what)<<20)|(item<<14)|(n&16383);
}
// Medicine works from its own slots.
medicine_ready :: (f:*Fighter,kind:u32)->bool {
    n:=f.bandages; if kind==2 n=f.kits;
    return n!=0 && !(net_match.elimination && f.stash.stored_meds&kind);
}
inventory_shoe :: (item:u32)->bool { return item==34 || item==58 || item==59; }
inventory_weights:[60]u32=.[0,1500,800,1500,250,1500,2,5,2,2,2,250,150,500,50,500,10,35,10,15,40,1,25,0,20,1,5,30,10,1,50,
    50,50,10,25,10,5,10,300,10,50,50,250,100,100,100,1,1,1,1,800,800,800,100,750,1,1,1,25,25];
inventory_weight :: (item:u32)->u32 {
    if item>59 return 0;
    return inventory_weights[item];
}
inventory_weapon :: (item:u32)->bool {
    return (item>=1 && item<=5) || (item>=43 && item<=45) || (item>=50 && item<=54);
}
inventory_gear :: (item:u32)->bool {
    return inventory_weapon(item) || (item>=11 && item<=15) || item==24 ||
        (item>=30 && item<=37) || item==42 || item==58 || item==59;
}
inventory_count :: (f:*Fighter,item:u32)->u32 {
    if !item || item>59 || item==23 return 0;
    s:=*f.stash;
    if inventory_weapon(item) { n:u32; for f.cells if it==item n+=1; return n; }
    if gun_caliber(item) return f.reserve[gun_caliber(item)-1];
    if item==11 || item==42 return cast(u32)(f.helmet!=0 && s.head==item);
    if item==12 || item==13 return cast(u32)(s.pack==item-11);
    if item==14 || item==15 return cast(u32)(f.vest>0 && s.vest_kind==item-13);
    if item==16 return f.frags;
    if item==21 return f.bandages;
    if item==22 return f.kits;
    if item==24 return s.waist;
    if item==30 return s.ghillie;
    if inventory_shoe(item) return cast(u32)(s.feet==item);
    if garment(item) return cast(u32)garment_worn(f,item);
    return s.counts[item];
}
inventory_condition :: (f:*Fighter,item:u32)->u32 {
    if inventory_weapon(item) { c:=cell_find(f,item,true); if c return inventory_finish(f,item,f.cell_look[c-1]); return 0; }
    if item==11 || item==42 return inventory_finish(f,item,f.stash.helmet_finish)+4-f.helmet_hits;
    if item==14 || item==15 return inventory_finish(f,item,f.stash.vest_finish)+cast(u32)(f.vest+0.5);
    if item==12 || item==13 return inventory_finish(f,item,f.stash.pack_finish);
    if inventory_shoe(item) return inventory_finish(f,item,f.stash.feet_finish);
    if garment(item) return garment_finish(f,item);
    return 0;
}
inventory_load :: (f:*Fighter)->u32 {
    load:u32;
    for k:1..59 { i:=cast(u32)k; if !inventory_gear(i) load+=inventory_weight(i)*inventory_count(f,i); }
    for e:f.stash.spare load+=inventory_weight(e.item);
    return load;
}
// A shirt and pants hold 50 each, the belt pouch 100 or a waist pack 300.
ADMIN_PACK_ROOM :: 1000000000; // the owner's choice: every military backpack in Training is one without a limit
inventory_room :: (pack:u32,waist:u32,shredded:u32)->u32 {
    if net_round.training && pack==2 return ADMIN_PACK_ROOM;
    room:=100+pack*1000; if waist room+=200;
    if !(shredded&1) room+=50; if !(shredded&2) room+=50;
    return room;
}
inventory_capacity :: (f:*Fighter)->u32 { return inventory_room(f.stash.pack,f.stash.waist,f.stash.shredded); }
inventory_fits :: (f:*Fighter,item:u32,n:u32)->u32 {
    if !n || !inventory_weight(item) return 0;
    if inventory_gear(item) return 1;
    used:=inventory_count(f,item); if used>=65535 return 0;
    room:=65535-used;
    if net_match.elimination {
        load:=inventory_load(f); cap:=inventory_capacity(f);
        if load>=cap return 0;
        limit:=(cap-load)/inventory_weight(item);
        if limit<room room=limit;
    }
    if n>room return room;
    return n;
}
inventory_stack :: (f:*Fighter,item:u32,count:u32) {
    if gun_caliber(item) f.reserve[gun_caliber(item)-1]=count;
    else if item==16 f.frags=count;
    else if item==21 f.bandages=count;
    else if item==22 f.kits=count;
    else f.stash.counts[item]=cast(u16)count;
    if item>=16 && item<=19 && !count {
        c:=cell_find(f,item); if c cell_clear(f,c);
        if f.frag_equipped && f.throw_kind==item-16 f.frag_equipped=false;
    }
}
cell_clear :: (f:*Fighter,c:u32) { f.cells[c-1]=0; f.cell_rounds[c-1]= -1; f.cell_look[c-1]=0; }
// Two cells trade places. A draw that waits follows its gun.
cell_swap :: (f:*Fighter,a:u32,b:u32) {
    if a==b return; i:=a-1; j:=b-1;
    f.cells[i],f.cells[j]=f.cells[j],f.cells[i]; f.cell_rounds[i],f.cell_rounds[j]=f.cell_rounds[j],f.cell_rounds[i]; f.cell_look[i],f.cell_look[j]=f.cell_look[j],f.cell_look[i];
    if f.switch_queue==a f.switch_queue=b; else if f.switch_queue==b f.switch_queue=a;
}
cell_loaded :: (f:*Fighter,c:u32)->u32 { // rounds in this copy
    n:=gun_number(f.cells[c-1]); if !n || n>CALIBERS return 0;
    if f.cell_rounds[c-1]>=0 return cast(u32)f.cell_rounds[c-1];
    return f.magazine[n-1];
}
grenade_unbind :: (f:*Fighter,c:u32) {
    if f.frag_equipped && f.throw_kind==f.cells[c-1]-16 f.frag_equipped=false;
    cell_clear(f,c); f.switch_queue=0;
}
grenade :: (item:u32)->bool { return item>=16 && item<=19; }
// In a round the first pickup of a grenade takes a free cell. A choice from
// the pack takes one as well, or draws the stack directly in free play.
grenade_bind :: (f:*Fighter,item:u32,cell:u32=0)->u32 {
    to:=cell;
    c:=cell_find(f,item);
    if !to { if c return c; to=cell_find(f,0); if !to { inventory_note(f,.PICK_SLOT); return 0; } }
    if c { cell_swap(f,c,to); return to; }
    old:=f.cells[to-1];
    if grenade(old) grenade_unbind(f,to);
    else if old {
        ok,condition:=inventory_remove(f,old,1,cell=to);
        if !ok || !inventory_store(f,old,condition) { inventory_note(f,.SPACE); return 0; }
    }
    f.cells[to-1]=item; f.cell_rounds[to-1]= -1; f.cell_look[to-1]=0;
    return to;
}
// A gun that lost its cell to the last inventory_give in free play.
inventory_traded:Stored_Item;
inventory_store :: (f:*Fighter,item:u32,condition:u32)->bool {
    if net_match.elimination && inventory_load(f)+inventory_weight(item)>inventory_capacity(f) return false;
    for *e:f.stash.spare if !e.item && it_index<pack_slots() { e.*=.{item,condition}; return true; }
    return false;
}
// The place `to` is a cell, TO_PACK, or 0 for wherever it goes by itself.
// Nothing changes when it returns false, apart from the notice.
inventory_give :: (f:*Fighter,item:u32,count:u32,condition:u32,stored:=false,to:u32=0)->bool {
    before:=f.*; inventory_traded=.{};
    if give_item(f,item,count,condition,stored,to) return true;
    said:=f.notice; f.*=before; if said==f.notice inventory_note(f,.SPACE); else f.notice=said;
    inventory_traded=.{}; return false;
}
give_item :: (f:*Fighter,item:u32,count:u32,given:u32,stored:bool,to:u32)->bool {
    condition:=given; if to>TO_BODY return false;
    if to==TO_BODY && (!worn_over(f,item) || !net_match.elimination) return give_item(f,item,count,given,stored,0);
    if !count || inventory_fits(f,item,count)!=count return false;
    s:=*f.stash; round:=net_match.elimination;
    if !inventory_gear(item) {
        had:=inventory_count(f,item);
        inventory_stack(f,item,had+count); if !round return true;
        // An existing stack keeps the player's choice of place.
        if (item==21 || item==22) && (!had || to) { kind:=item-20; if to==TO_PACK s.stored_meds|=kind; else s.stored_meds&=~kind; }
        if grenade(item) && to!=TO_PACK && (to || (!had && cell_find(f,0))) return grenade_bind(f,item,to)!=0;
        n:=gun_caliber(item); if n && !f.holstered && gun_number(f.slot)==n && !f.magazine[n-1] gun_reload(f,false);
        return true;
    }
    wear:=condition%1000; finish:=condition-wear; look:=item_looks[item];
    condition=wear+finish;
    if to==TO_BODY {
        // The owner wants to change a skin without carrying both pieces.
        if (f.heal_ticks && !armor(item)) || f.throw_tick || (f.reload_ticks && !helmet(item)) { inventory_note(f,.NO_EQUIP); return false; }
        old:Stored_Item; old.item=worn_over(f,item); old.condition=inventory_condition(f,old.item);
        if item>=31 && item<=37 s.shredded|=garment_bit(item);
        else if helmet(item) f.helmet=0;
        else if item==14 || item==15 f.vest=0;
        else if item==12 || item==13 s.pack=0;
        else s.feet=0;
        if !give_item(f,item,count,given,stored,0) return false;
        inventory_traded=old; return true;
    }
    if to==TO_PACK && (round || inventory_weapon(item)) return inventory_store(f,item,full_condition(item,condition));
    if inventory_weapon(item) {
        n:=gun_number(item);
        if round {
            c:=cell_find(f,0);
            if to {
                old:=f.cells[to-1];
                if c cell_swap(f,c,to);
                else if grenade(old) grenade_unbind(f,to);
                else {
                    ok,look:=inventory_remove(f,old,1,cell=to); if !ok { inventory_note(f,.NO_SWAP); return false; }
                    if !inventory_store(f,old,look) { if stored return false; inventory_traded=.{old,look}; }
                }
                c=to;
            } else if !c { if stored { inventory_note(f,.GUN_SLOT); return false; } return inventory_store(f,item,condition); }
            rounds:s32= -1; if cell_find(f,item) rounds=0;
            f.cells[c-1]=item; f.cell_rounds[c-1]=rounds; f.cell_look[c-1]=condition;
            if f.holstered && !f.frag_equipped && !f.switch_queue gun_select(f,null,c,false);
            if !f.holstered && f.slot==item && !f.magazine[n-1] { gun_nock(f); gun_reload(f,false); }
        } else if cell_find(f,item) {
            // A second copy of a held gun gives its ammunition.
            ammo:=gun_specs[n-1].box;
            if stored || !ammo || inventory_fits(f,gun_ammo_item(n),ammo)<ammo { inventory_note(f,.WORN); return false; }
            f.reserve[n-1]+=ammo;
        } else {
            // Fill an empty cell first, then trade with the gun in hand. A
            // gun keeps its own rounds in free play, wherever it goes.
            held:=cell_active(f); c:=to; if !c c=cell_find(f,0);
            if !c c=held;
            if c>3 c=1;
            old:Stored_Item=.{f.cells[c-1],f.cell_look[c-1]};
            if stored && old.item && !inventory_store(f,old.item,old.condition) return false;
            if !stored inventory_traded=old;
            cell_clear(f,c); f.cells[c-1]=item; f.cell_look[c-1]=condition;
            if c==held f.switch_queue=c;
            else if f.holstered && !f.frag_equipped gun_select(f,null,c,false);
        }
    } else if item==11 || item==42 {
        if !wear wear=4;
        if wear>4 return false;
        if f.helmet && !stored && 4-f.helmet_hits>=wear return inventory_store(f,item,finish+wear);
        if f.helmet && round && !gear_displace(f,s.head,stored,inventory_capacity(f)) return false;
        s.head=item; s.helmet_finish=finish; f.helmet=1; f.helmet_hits=4-wear;
    } else if item==14 || item==15 {
        max_hp:=(item-13)*25; if !wear wear=max_hp;
        if wear>max_hp return false;
        if !stored && f.vest>0 return inventory_store(f,item,finish+wear); // the owner wants to change armor by hand
        if f.vest>0 && round && !gear_displace(f,13+s.vest_kind,stored,inventory_capacity(f)) return false;
        f.vest=cast(float)wear; s.vest_kind=item-13; s.vest_finish=finish;
    } else if item==12 || item==13 {
        if stored && s.pack==item-11 && !round { inventory_note(f,.WORN); return false; }
        if !stored && s.pack>=item-11 return inventory_store(f,item,condition);
        if s.pack && round && !gear_displace(f,11+s.pack,stored,inventory_room(item-11,s.waist,s.shredded)) return false;
        s.pack=item-11; s.pack_finish=finish;
        if round && inventory_load(f)>inventory_capacity(f) return false; // a smaller pack for a full one
    } else if inventory_shoe(item) {
        // Boots and Trail runners come off the ground straight onto the feet, as a
        // military pack replaces a Jansport. The old pair goes into storage,
        // or takes the new pair's place when it does not fit.
        if s.feet && !stored && (item==59 || s.feet!=59) return inventory_store(f,item,condition);
        old:Stored_Item=.{s.feet,inventory_condition(f,s.feet)};
        if old.item && !inventory_store(f,old.item,old.condition) { if stored return false; inventory_traded=old; }
        s.feet=item; s.feet_finish=finish;
    } else if garment(item) {
        if !round || (item>=35 && !finish) { inventory_note(f,.UNAVAILABLE); return false; }
        if garment_worn(f,item) {
            if !stored return inventory_store(f,item,condition);
            // The stored piece already left the pack, so the worn one fits.
            if !inventory_store(f,item,garment_finish(f,item)) return false;
        }
        s.cloth[item-31]=cast(u16)(finish/1000); s.shredded&=~garment_bit(item);
    } else if item==24 && !s.waist s.waist=1;
    else if item==30 && !s.ghillie s.ghillie=1;
    else { if stored { inventory_note(f,.WORN); return false; } return inventory_store(f,item,condition); }
    return true;
}
// What comes off when this goes on: a helmet, vest, backpack, pair of shoes or piece of clothing.
worn_over :: (f:*Fighter,item:u32)->u32 {
    if helmet(item) return ifx f.helmet then f.stash.head else 0;
    if item==14 || item==15 return ifx f.vest>0 then 13+f.stash.vest_kind else 0;
    if item==12 || item==13 return ifx f.stash.pack then 11+f.stash.pack else 0;
    if inventory_shoe(item) return f.stash.feet;
    if garment(item) return ifx garment_worn(f,item) then item else 0;
    return 0;
}
// New armor in the pack shows how much it can take.
full_condition :: (item:u32,condition:u32)->u32 {
    if condition%1000 return condition;
    if item==11 || item==42 return condition+4;
    if item==14 || item==15 return condition+(item-13)*25;
    return condition;
}
// Worn gear makes way for a better piece. With no room it lies where the new
// piece was, unless that came out of the pack.
gear_displace :: (f:*Fighter,item:u32,stored:bool,limit:u32)->bool {
    condition:=inventory_condition(f,item);
    if inventory_load(f)+inventory_weight(item)<=limit for *e:f.stash.spare if !e.item && it_index<pack_slots() { e.*=.{item,condition}; return true; }
    if stored return false;
    inventory_traded=.{item,condition}; return true;
}
inventory_overflow:Stored_Item; // rounds, with their count, that a dropped gun leaves beside it
inventory_remove :: (f:*Fighter,item:u32,count:u32,entry:u32=0,cell:u32=0,dropping:=false)->bool,u32 {
    inventory_overflow=.{};
    if !count || !inventory_weight(item) || f.heal_ticks || f.throw_tick || f.reload_ticks return false,0;
    s:=*f.stash; round:=net_match.elimination;
    if entry {
        if entry>PACK_SLOTS || count!=1 || s.spare[entry-1].item!=item return false,0;
        condition:=s.spare[entry-1].condition; s.spare[entry-1]=.{};
        // Someone else sees the finish it had in this pack.
        return true,condition%1000+inventory_finish(f,item,condition-condition%1000);
    }
    n:=inventory_count(f,item); if n<count return false,0;
    condition:=inventory_condition(f,item);
    if inventory_weapon(item) {
        c:=cell; if !c c=cell_find(f,item,true); if !c c=cell_find(f,item);
        k:=gun_number(item)-1;
        if !c || c>3 || f.cells[c-1]!=item || count!=1 return false,0;
        native:=f.cell_rounds[c-1]<0; condition=inventory_finish(f,item,f.cell_look[c-1]);
        if round && k<CALIBERS {
            // Rounds that cannot return to the pack go with a dropped gun.
            rounds:=cell_loaded(f,c); room:=inventory_fits(f,gun_ammo_item(k+1),rounds);
            if room<rounds { if !dropping return false,0; inventory_overflow=.{gun_ammo_item(k+1),rounds-room}; }
            f.reserve[k]+=room; if native f.magazine[k]=0;
        }
        cell_clear(f,c);
        if native {
            if f.slot==item && !f.holstered { f.holstered=true; f.since=600; f.aim=false; }
            // The other copy takes over the magazine.
            c=cell_find(f,item);
            if c && k<CALIBERS { f.magazine[k]=cast(u32)f.cell_rounds[c-1]; f.cell_rounds[c-1]= -1; }
        }
        return true,condition;
    }
    if count!=1 && inventory_gear(item) return false,0;
    if item==11 || item==42 { f.helmet=0; f.helmet_hits=0; }
    else if item==14 || item==15 { f.vest=0; s.vest_kind=0; }
    else if item==12 || item==13 {
        if round && inventory_load(f)>inventory_room(0,s.waist,s.shredded) return false,0;
        s.pack=0;
    } else if item==24 {
        if round && inventory_load(f)>inventory_room(s.pack,0,s.shredded) return false,0;
        s.waist=0;
    } else if item==30 s.ghillie=0;
    else if inventory_shoe(item) { s.feet=0; s.feet_finish=0; }
    else if garment(item) {
        torn:=s.shredded|garment_bit(item); if inventory_load(f)>inventory_room(s.pack,s.waist,torn) return false,0;
        s.shredded=torn; s.cloth[item-31]=0;
    } else inventory_stack(f,item,n-count);
    return true,condition;
}
// Zero follows the wardrobe again.
inventory_reskin :: (f:*Fighter,item:u32,entry:u32,cell:u32)->bool {
    s:=*f.stash; if item>59 || !item_looks[item] return false;
    if entry {
        if entry>PACK_SLOTS || s.spare[entry-1].item!=item return false;
        e:=*s.spare[entry-1]; e.condition=e.condition%1000+inventory_finish(f,item,0); return true;
    }
    if inventory_weapon(item) { c:=cell; if !c c=cell_find(f,item,true); if !c || c>3 || f.cells[c-1]!=item return false; f.cell_look[c-1]=0; return true; }
    if !inventory_count(f,item) return false;
    if item==11 || item==42 s.helmet_finish=0;
    else if item==14 || item==15 s.vest_finish=0;
    else if item==12 || item==13 s.pack_finish=0;
    else if inventory_shoe(item) s.feet_finish=0;
    else if garment(item) s.cloth[item-31]=0;
    else return false;
    return true;
}
// A wardrobe choice, at any time, under the canopy too. Finishes already on
// worn gear stay as they are.
ward_step :: (id:u32,f:*Fighter,item:Loot_Command) {
    if item.op!=WARD_OP || !id || item.item>CHUTE_SLOT || (item.entry>0 && !(item.item==9 && item.entry==LOOK_NO_HAT)) return;
    if item.item==MACHETE_SLOT && item.entry && !machete_finish(cast(int)item.entry) return;
    f.stash.own[item.item]=cast(u16)item.entry;
}
helmet :: (item:u32)->bool { return item==11 || item==42; }
armor :: (item:u32)->bool { return helmet(item) || item==14 || item==15; }
// A spare goes on, and what it replaces takes its place in storage.
inventory_wear :: (f:*Fighter,item:Loot_Command) {
    if !item.entry || item.entry>PACK_SLOTS || item.quantity>3 return;
    trial:=f.*;
    // An unmarked spare stays unmarked when its holder puts it on.
    raw:=f.stash.spare[item.entry-1].condition;
    if helmet(item.item) trial.reload_ticks=0; // the owner lets a helmet go on during a reload, which goes on too
    if armor(item.item) trial.heal_ticks=0; // nor does treatment keep armor off, or end for it
    ok,condition:=inventory_remove(*trial,item.item,1,item.entry); if ok condition=raw;
    if ok ok=inventory_give(*trial,item.item,1,condition,true,item.quantity); else inventory_note(*trial,.NO_EQUIP);
    trial.reload_ticks=f.reload_ticks; trial.heal_ticks=f.heal_ticks; if ok f.*=trial; else f.notice=trial.notice;
}
// Out of a cell, or off the body, into the pack.
inventory_stow :: (f:*Fighter,item:Loot_Command) {
    if grenade(item.item) { c:=item.entry; if !c c=cell_find(f,item.item); if net_match.elimination && c && c<=3 && f.cells[c-1]==item.item grenade_unbind(f,c); return; }
    if !inventory_gear(item.item) || !(net_match.elimination || inventory_weapon(item.item)) return;
    trial:=f.*;
    ok,condition:=inventory_remove(*trial,item.item,1,cell=item.entry);
    if ok && inventory_store(*trial,item.item,condition) f.*=trial;
    else inventory_note(f,ifx ok || (!f.reload_ticks && !f.heal_ticks) then Note.SPACE else Note.NO_STORE);
}
grenade_place :: (f:*Fighter,item:u32,to:u32)->u32 {
    before:=f.*; c:=grenade_bind(f,item,to);
    if !c { said:=f.notice; f.*=before; f.notice=said; }
    return c;
}
cell_trade :: (f:*Fighter,item:Loot_Command,live:bool) {
    a:=item.item; b:=item.entry;
    if a>=1 && a<=3 && b>=1 && b<=3 && f.cells[a-1] && (live || !net_match.elimination) cell_swap(f,a,b);
}
inventory_step :: (id:u32,p:*Walker,f:*Fighter,item:Loot_Command,m:Motion_Input,a:*Game_Actions,v:*Vehicle_Action) {
    // Ignore keys without medicine behind them before they cancel a search.
    if a.bandage && !medicine_ready(f,1) a.bandage=false;
    if a.kit && !medicine_ready(f,2) a.kit=false;
    if id supply_access(id,p,f,item,m,a.*);
    if id && f.hp>0 && net_match.elimination && !(net_round.active && net_round.phase>=ROUND_DONE) work_step(id,p,f,item,!vehicle_seated(id) && walk_fast(p));
    if item.op==REPORT_OP { report_player(id); return; }
    // The client sends this by itself, on every tick while a finish is refused, so
    // it must not take the place of what the player does.
    if item.op==WARD_OP { ward_step(id,f,item); if id && a.interact loot_step(id,p,f,.{},m,a,v); return; }
    if !id || f.hp<=0 || f.throw_tick || p.roll return;
    live:=net_match.elimination && !(net_round.active && net_round.phase!=ROUND_LIVE);
    if item.op==MED_OP && !f.heal_ticks { if item.item==21 && f.bandages || item.item==22 && f.kits { kind:=item.item-20; if item.entry f.stash.stored_meds|=kind; else f.stash.stored_meds&=~kind; } return; }
    if item.op==GEL_OP { a.gel=net_match.elimination && f.stash.counts[29]!=0; return; }
    if item.op==SKIN_OP { if net_match.elimination && !inventory_reskin(f,item.item,item.entry,item.quantity) inventory_note(f,.UNAVAILABLE); return; }
    if item.op==INSPECT_OP { a.inspect=true; return; }
    if vehicle_seated(id) {
        if item.op>=3 && item.op<=6 cargo_step(id,f,item);
        else if item.op==2 && (armor(item.item) || inventory_weapon(item.item)) inventory_wear(f,item); // the owner lets riders change helmets and vests and arrange their weapon slots
        else if item.op==7 && (grenade(item.item) || inventory_weapon(item.item)) inventory_stow(f,item);
        else if item.op==9 && live && grenade(item.item) && item.quantity>=1 && item.quantity<=3 && inventory_count(f,item.item) grenade_place(f,item.item,item.quantity);
        else if item.op==CELL_OP cell_trade(f,item,live);
        return;
    }
    if item.op==GLASSES_OP { a.slot=6; return; }
    if item.op==9 {
        // Empty hands, a held gun, a grenade or the arrow to shoot.
        c:=item.entry; if c>3 || (c && f.cells[c-1]!=item.item) return;
        if !item.item a.slot=4;
        else if inventory_weapon(item.item) { if !c c=cell_find(f,item.item,true); if !c c=cell_find(f,item.item); if c a.slot=c; }
        else if grenade(item.item) && inventory_count(f,item.item) {
            if net_match.elimination { if live && item.quantity<=3 { c=grenade_place(f,item.item,item.quantity); if c a.slot=c; } }
            else {
                gun_equip(f,p,false,0); f.frag_equipped=true; f.throw_kind=item.item-16;
                f.switch_queue=0; if !walk_choices f.heal_ticks=0; f.held=a.trigger;
            }
        } else if item.item>=55 && item.item<=57 && f.stash.counts[item.item] && !f.reload_ticks && f.nock!=item.item-55 {
            // Changing arrows lifts the nocked one off the string.
            for 9..11 f.magazine[it-1]=0;
            f.nock=item.item-55; gun_nock(f);
            if !f.holstered && gun_bow(gun_number(f.slot)) gun_reload(f,hands_busy(p));
        }
        return;
    }
    if item.op==CELL_OP {
        cell_trade(f,item,live); return;
    }
    if item.op<=1 { loot_step(id,p,f,item,m,a,v); return; }
    if p.y>0 && !(item.op==2 && armor(item.item)) || item.op!=2 && item.op!=7 && item.op!=8 return; // the owner lets armor go on in the air
    if item.op==7 { inventory_stow(f,item); return; }
    if !inventory_gear(item.item) return;
    if item.op==2 inventory_wear(f,item);
    n:=gun_number(item.item); k:=n-1;
    if item.op==8 && live && n && n<=CALIBERS {
        c:=item.entry; if !c c=cell_find(f,item.item,true);
        if !c || c>3 || f.cells[c-1]!=item.item return;
        if f.reload_ticks || f.heal_ticks { inventory_note(f,.NO_UNLOAD); return; }
        rounds:=cell_loaded(f,c); if !rounds { inventory_note(f,.EMPTY); return; }
        amount:=inventory_fits(f,gun_ammo_item(n),rounds); if !amount { inventory_note(f,.SPACE); return; }
        if f.cell_rounds[c-1]>=0 f.cell_rounds[c-1]-=cast(s32)amount; else f.magazine[k]-=amount;
        f.reserve[k]+=amount;
    }
}
// Match=1 preserves the equipped headshot probe. Match=2 uses
// roundserver.disableLoadout, including its five initial bandages.
inventory_spawn :: (f:*Fighter) {
    own:=f.stash.own; f.*=.{}; f.stash.own=own;
    if net_match.scavenge {
        f.cells=.[0,0,0]; f.holstered=true;
        for *f.magazine it.*=0; for *f.reserve it.*=0;
        f.frags=0; f.kits=0;
        return;
    }
    for i:17..20 f.stash.counts[i]=1;
    f.stash.counts[55]=20; f.stash.counts[56]=5; f.stash.counts[57]=5;
}
