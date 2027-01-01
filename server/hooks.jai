// What the rules leave to the server, see shared/hooks.jai. Every tick, so that it also holds for new scripts.
hooks_open :: () {
    h:=*server_part;
    h.rider_keyed=server_rider_keyed;
    h.supply_wait=server_supply_wait;
    h.field_took=server_field_took;
    h.report_player=server_report_player;
    h.car_strike=server_car_strike;
    h.vehicle_crash=server_vehicle_crash;
    h.impact_break=server_impact_break;
}

server_rider_keyed :: (c:*Vehicle_Frame)->bool {
    for id:c.occupants if id && id<=server_peers.count {
        rider:=*server_peers[id-1].fighter;
        if rider.hp>0 && inventory_count(rider,49)>0 return true;
    }
    return false;
}
server_supply_wait :: (p:*Walker,f:*Fighter) {
    near:=false; at:=0;
    for *d:net_drops if d.id==f.crate { near=net_drop_items[it_index]==SUPPLY_ITEM && loot_near(p,d) && loot_seen(p,d.x,d.y+loot_height(SUPPLY_ITEM)*0.55,d.z); at=it_index; break; }
    if !near { f.crate=0; f.crate_ticks=0; return; }
    if f.crate_ticks { f.crate_ticks-=1; if !f.crate_ticks net_drop_condition[at]=1; }
}
server_field_took :: (i:int) { training_took[i]=server_clock; }

// A car drives through a fence or a pane.
server_impact_break :: (key:u32,speed:float,at:V3)->bool {
    e:Break_Event; e.key=key; e.speed=speed; e.x=at[0]; e.y=at[1]; e.z=at[2];
    return net_break_append(e); // the car passes through either way
}
