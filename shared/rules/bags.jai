Bag_Slot :: struct { bag,item,count,condition:u32; }
net_bags:[8192]Bag_Slot;
// Slots are stable for the life of a bag. A transfer names both the bag
// and a one-based entry. Late commands cannot remove a recycled entry.
bag_prompt:u32;
bag_fresh:bool;
bag_take :: (p:*Walker,f:*Fighter,id:u32,index:int,entry:u32,quantity:u32,to:u32=0) {
    if index<0 || index>=net_drops.count return;
    b:=*net_drops[index]; crate:=net_drop_items[index]==SUPPLY_ITEM;
    if !b.id || (net_drop_items[index] && !crate) || (crate && !net_drop_condition[index]) return;
    if !entry {
        if bag_fresh bag_prompt=b.id;
        return;
    }
    if entry>net_bags.count return;
    e:=*net_bags[entry-1];
    if e.bag!=b.id || !e.count return;
    n:=e.count;
    if quantity && quantity<n n=quantity;
    n=inventory_fits(f,e.item,n);
    if !n { inventory_note(f,.SPACE); return; }
    before:=f.*; if !inventory_give(f,e.item,n,e.condition,to=to) return;
    if inventory_traded.item && crate { // the owner asked that a crate takes nothing back
        traded:=inventory_traded; inventory_traded=.{}; slot:=loot_free(); spot:Frag_Drop; if slot>=0 spot=loot_spot(p,1);
        if !spot.id { f.*=before; inventory_note(f,.NO_ROOM); return; }
        loot_publish(slot,spot,traded.item,traded.condition); loot_emit(1,id,spot.x,spot.y,spot.z,traded.item);
    }
    if inventory_traded.item && n<e.count { f.*=before; inventory_traded=.{}; inventory_note(f,.SPACE); return; } // no place for the old one
    inventory_note(f,.GOT,e.item,n);
    // What was traded stays in the bag in place of the piece taken.
    if inventory_traded.item && n==e.count {
        e.item=inventory_traded.item; e.condition=inventory_traded.condition; e.count=1; inventory_traded=.{};
        loot_emit(2,id,b.x,b.y,b.z,0); return;
    }
    loot_emit(2,id,b.x,b.y,b.z,0);
    bag_spend(f,b,e,n,crate);
}
bag_spend :: (f:*Fighter,b:*Frag_Drop,e:*Bag_Slot,n:u32,crate:bool) {
    e.count-=n; if e.count return;
    e.*=.{}; b.count-=1;
    if !b.count { b.*=.{}; if crate { f.crate=0; supply_index(); } }
}
