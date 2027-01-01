//
// The inventory: what is worn, carried and near, with the recipes beside it. Everything here is a request, which the
// server answers. Positions are on a 1920 x 1080 page from the top left.
//

Inv_Kind :: enum u8 { NONE; STACK; SPARE; CELL; WORN; MED; LOOT; CARGO; }
Inv_Cell :: struct {
    kind: Inv_Kind;
    item,count,condition,source,entry: u32;    // entry is a spare, a bag or cargo row, or a cell
    locked: bool;                              // in a supply drop that has not been searched
    x,y: float;
    qty,text,art,slot,key: int;                // slot is the item that belongs here, art 1 the fists and 2 the binoculars, key + 1
}
Inv_Side :: enum u8 { CARRY; NEAR; WORN; }
inv_open,inv_suppress: bool;
inv_tab,inv_escape,inv_right,inv_left,inv_confirm: bool; // last frame's buttons
inv_rows:  [2][448] Inv_Cell;
inv_total,inv_scroll: [2] int;
inv_worn:  [19] Inv_Cell;                      // from one
inv_bag,inv_crate: u32;                        // the bag this page is limited to, and the crate it already opened for
inv_solo,inv_ride: bool;                       // a round, and sitting in a vehicle
inv_x,inv_y: float;
Inv_Mark :: struct { side:Inv_Side; n:int; item:u32; on:bool; since:float64; }
inv_side: Inv_Side; inv_index: int; inv_focused,inv_by_key: bool;
inv_chosen,inv_hover: Inv_Mark;
Inv_Button :: enum u8 { NONE; UP; DOWN; SPLIT; CANCEL; }
inv_over_button: Inv_Button;
Inv_Drag :: struct { on,moved,one,all:bool; x,y:float; e:Inv_Cell; target:int; }
inv_drag: Inv_Drag;
Inv_Split :: struct { on:bool; e:Inv_Cell; n:u32; x,y:float; typing:bool; }
inv_split: Inv_Split;
Inv_Do :: enum u8 { LOOT; REFUEL; MOVE; DROP; SHRED; UNLOAD; USE; NOCK; EQUIP; SKIN; WEAR; }
Inv_Menu_Row :: struct { name:string; act:Inv_Do; on:bool; }
Inv_Menu :: struct { on:bool; x,y:float; e:Inv_Cell; rows:[8]Inv_Menu_Row; count,focus:int; }
inv_menu: Inv_Menu;
INV_MENU_W :: 164.0; INV_ROW :: 25.0;
inv_recipe_over: int= -1; inv_over_time: float64; // the recipe under the pointer
inv_said,inv_said_life: u32; inv_said_until: float64; inv_said_text: string; inv_got_until: float64; inv_got_item: u32;
Inv_Got :: struct { item,count:u32; time:float64; }
inv_got_list: [5] Inv_Got; inv_got_count: int; // what a match lists under the crosshair, newest first

// What can be asked for. One request goes out with each command.
inv_busy :: ()->bool { return net_item.op!=0 || net_item.drop!=0 || net_item.take!=0; }
inv_ask :: (c:Loot_Command) {
    if inv_busy() return;
    // Anything asked of a closed supply drop starts its search.
    if c.take for d:net_drops if d.id==c.take && net_drop_items[it_index]==SUPPLY_ITEM && !supply_opened(d.id) { if net_combat.crate!=d.id net_item=.{take=d.id}; return; }
    net_item=c;
}
inv_reset :: () {
    inv_open=false; inv_bag=0; inv_drag=.{}; inv_split.on=false; inv_menu.on=false; inv_chosen=.{}; inv_hover=.{};
    inv_recipe_over= -1; inv_by_key=false; inv_over_button=.NONE;
}
inv_close :: () { if inv_open && net_combat.crate && !net_combat.crate_ticks net_item=.{0,0,0,0,0,10}; inv_reset(); }
inv_show :: (bag:u32) {
    inv_reset(); inv_open=true; inv_bag=bag; inv_scroll=.[0,0]; inv_focused=false;
    inv_side=.NEAR; inv_index=0; inv_ride=vehicle_seated(net_id); inv_refresh();
    if !inv_total[1] { inv_side=ifx inv_total[0] then Inv_Side.CARRY else .WORN; if inv_side==.WORN inv_index=INV_LAYOUT_FIRST; }
}
// InventoryWindow's order of the 18 equipment cells.
INV_LAYOUT :: int.[3,9,2,4,16,17, 1,7,8,5,10,12, 18,13,14,6,11,15];
INV_LAYOUT_FIRST :: 3;
inv_place :: (cell:int)->int { list:=INV_LAYOUT; for list if it==cell return it_index; return 0; }
inv_push :: (side:Inv_Side,e:Inv_Cell) {
    if !e.item || e.item>59 || !e.count return;
    s:=cast(int)side; if inv_total[s]>=448 return;
    c:=e; c.qty=0; if c.count>1 c.qty=cast(int)c.count;
    inv_rows[s][inv_total[s]]=c; inv_total[s]+=1;
}
inv_equip :: (cell:int,slot:int,item:u32)->*Inv_Cell {
    at:=inv_place(cell); xs:=float.[80,159,242,478,558,638];
    e:=*inv_worn[cell]; e.*=.{}; e.x=xs[at%6]; e.y=176+cast(float)(at/6)*75; e.slot=slot;
    n:=ifx item then inventory_count(*net_combat,item) else 0; if !n return e;
    e.kind=.WORN; e.item=item; e.count=n; e.condition=inventory_condition(*net_combat,item);
    return e;
}
inv_equipment :: () {
    f:=*net_combat; s:=*f.stash;
    shoes:=s.feet; if !shoes shoes=34;
    cells:=int.[7,13,1,14,3,9,2]; 
    for cells {
        item:=31+cast(u32)it_index; if item==34 item=shoes;
        e:=inv_equip(it,31+it_index,item);
        if !inv_solo {
            // Practice clothing comes straight from the wardrobe.
            e.kind=.NONE; e.item=0; e.count=0; look:=inventory_finish(f,item,0);
            if item!=33 && item!=35 && item!=36 && item!=37 e.text=cast(int)item;
        }
    }
    if f.helmet inv_equip(2,11,s.head);
    if s.ghillie inv_equip(7,31,30);
    vest:u32; if f.vest>0 vest=13+s.vest_kind; inv_equip(8,14,vest);
    inv_equip(15,24,24);
    for i:0..2 {
        item:=f.cells[i]; e:=inv_equip(4+i,1,item); e.key=1+cast(int)Action.SLOT_1+i;
        if !e.item continue;
        e.kind=.CELL; e.entry=cast(u32)i+1; e.condition=0;
        if inventory_weapon(item) {
            e.count=1; e.condition=f.cell_look[i]; n:=gun_number(item);
            if gun_bow(n) e.qty=cast(int)gun_quiver(f); else if !gun_blade(n) e.qty=cast(int)(cell_loaded(f,e.entry)+f.reserve[n-1]);
        } else if e.count>1 e.qty=cast(int)e.count;
    }
    e:=inv_equip(10,0,0); e.art=1; e.text=TEXT_FISTS; e.key=1+cast(int)Action.HANDS;
    pack:u32; if s.pack pack=11+s.pack; inv_equip(11,12,pack);
    e=inv_equip(12,0,0); e.art=2; e.text=TEXT_BINOCULARS; e.key=1+cast(int)Action.BINOCULARS;
    for i:1..2 {
        item:u32; if medicine_ready(f,cast(u32)i) item=20+cast(u32)i;
        e=inv_equip(15+i,20+i,item); e.key=1+cast(int)(ifx i==1 then Action.BANDAGE else .MEDKIT);
        if e.item { e.kind=.MED; if e.count>1 e.qty=cast(int)e.count; }
    }
    key:u32; if inv_solo key=49; inv_equip(18,49,key);
}
// VehiclePanel shows the components above a shorter interior grid.
inv_parts :: ()->bool { return inv_ride && inv_solo; }
inv_visible :: (side:int)->int { if side==1 && inv_parts() return 12; return 20; }
inv_refresh :: () {
    f:=*net_combat; inv_solo=net_match.elimination; inv_total=.[0,0];
    // Spare helmets come first, so that they are at hand in a full pack. Owner's choice.
    spares :: (f:*Fighter,first:bool) { for f.stash.spare if it.item && helmet(it.item)==first inv_push(.CARRY,.{kind=.SPARE,item=it.item,count=1,entry=cast(u32)it_index+1,condition=it.condition}); }
    spares(f,true);
    // A stack in a quick slot leaves Carrying. Its bulk still counts.
    for k:1..59 {
        i:=cast(u32)k; if inventory_gear(i) || (i==49 && inv_solo) continue;
        if (i==21 || i==22) && medicine_ready(f,i-20) continue;
        if grenade(i) && inv_solo && cell_find(f,i) continue;
        inv_push(.CARRY,.{kind=.STACK,item=i,count=inventory_count(f,i)});
    }
    spares(f,false);
    if inv_parts() {
        for i:0..cast(int)net_cargo.count-1 { e:=net_cargo.items[i]; inv_push(.NEAR,.{kind=.CARGO,item=e.item,count=e.count,entry=e.id,condition=e.condition}); }
    } else {
        for *d:net_drops if d.id && (!inv_bag || d.id==inv_bag) && loot_near(*net_player,d) {
            item:=net_drop_items[it_index];
            crate:=item==SUPPLY_ITEM; if crate { crate=false; for e:net_bags if e.bag==d.id { crate=true; break; } } // the first snapshot in reach brings the contents
            if item==SUPPLY_ITEM && !crate inv_push(.NEAR,.{kind=.LOOT,item=item,count=1,source=d.id});
            else if item && !crate inv_push(.NEAR,.{kind=.LOOT,item=item,count=d.count,source=d.id,condition=net_drop_condition[it_index]});
            else for e:net_bags if e.bag==d.id inv_push(.NEAR,.{kind=.LOOT,item=e.item,count=e.count,source=d.id,entry=cast(u32)it_index+1,condition=e.condition,locked=crate && !supply_opened(d.id)});
        }
        if !inv_bag {
            field_nearby(*net_player);
            for j:0..field_near_count-1 { i:=field_near[j]; d:=field_drops[i]; inv_push(.NEAR,.{kind=.LOOT,item=field_items[i],count=d.count,source=d.id}); }
        }
    }
    inv_equipment();
    for s:0..1 { last:=(inv_total[s]-inv_visible(s)+3)/4*4; if last<0 last=0; if inv_scroll[s]>last inv_scroll[s]=last; }
    if inv_side!=.WORN { n:=inv_total[cast(int)inv_side]; if inv_index>=n inv_index=n-1; if inv_index<0 inv_index=0; } else if inv_index<1 inv_index=1;
    if inv_chosen.on { e:=inv_at(inv_chosen.side,inv_chosen.n); if !e || e.item!=inv_chosen.item inv_chosen.on=false; }
}
inv_at :: (side:Inv_Side,n:int)->*Inv_Cell {
    if side==.WORN { if n<1 || n>18 return null; return *inv_worn[n]; }
    s:=cast(int)side; if n<0 || n>=inv_total[s] return null; return *inv_rows[s][n];
}
inv_position :: (side:int,i:int)->float,float {
    y:=451+cast(float)(i/4)*69; if side==1 && inv_parts() y+=141;
    x:float=84; if side x=408; return x+cast(float)(i%4)*74,y;
}
inv_same :: (a:*Inv_Cell,b:*Inv_Cell)->bool { return a.kind==b.kind && a.item==b.item && a.count==b.count && a.source==b.source && a.entry==b.entry; }
inv_hit :: (x:float,y:float)->bool,Inv_Side,int {
    for 1..18 if near_to(x,inv_worn[it].x,37) && near_to(y,inv_worn[it].y,35) return true,.WORN,it;
    for side:0..1 for i:0..inv_visible(side)-1 {
        a,b:=inv_position(side,i); n:=i+inv_scroll[side];
        if near_to(x,a,37) && near_to(y,b,34) && n<inv_total[side] return true,cast(Inv_Side)side,n;
    }
    return false,.CARRY,0;
}
// amount 0 is the whole stack.
inv_move :: (e:*Inv_Cell,amount:u32=0) {
    if !e.item return; n:=amount; if !n || n>e.count n=e.count;
    cell:u32; if e.kind==.CELL cell=e.entry; spare:u32; if e.kind==.SPARE { spare=e.entry; n=1; }
    if inv_ride {
        if !inv_solo return;
        if e.kind==.CARGO inv_ask(.{0,n,0,e.item,e.entry,4}); else inv_ask(.{0,cell,n,e.item,spare,3});
    } else if e.kind==.LOOT inv_ask(.{e.source,n,0,e.item,e.entry,0});
    else { if spare inv_ask(.{0,0,1,e.item,spare,1}); else inv_ask(.{0,0,n,e.item,cell,0}); ui_play(.DROP); }
}
inv_split_open :: (e:Inv_Cell,x:float,y:float) { inv_split=.{true,e,e.count,car_min(x,1500-INV_MENU_W),car_min(y,940),false}; }
inv_tear :: (id:u32)->string { return ifx helmet(id) then "Salvage" else "Shred"; }
// Names and order follow ItemUseOptions and each item's option group.
inv_menu_open :: (e:*Inv_Cell,x:float,y:float) {
    m:=*inv_menu; m.*=.{}; m.focus= -1; f:=*net_combat; id:=e.item;
    add :: (name:string,act:Inv_Do,on:=true) { m:=*inv_menu; if m.count<m.rows.count { m.rows[m.count]=.{name,act,on}; m.count+=1; } }
    weapon:=inventory_weapon(id); carried:=e.kind!=.NONE && e.kind!=.LOOT && e.kind!=.CARGO;
    if e.kind==.CARGO { if id==20 add("Refuel Vehicle",.REFUEL,walk_abs(net_vehicle.speed)<0.5); add("Loot",.LOOT); if inv_solo && shred_yield(id).item add(inv_tear(id),.SHRED); }
    else if e.kind==.LOOT { add(ifx id==SUPPLY_ITEM || e.locked then "Search" else "Loot",.LOOT); if inv_solo && !e.locked && worn_over(f,id) add("Swap",.WEAR); if inv_solo && !e.locked && shred_yield(id).item add(inv_tear(id),.SHRED); }
    else if carried {
        if inv_solo && shred_yield(id).item add(inv_tear(id),.SHRED);
        if inv_solo && e.kind==.CELL && weapon && !inv_ride && cell_loaded(f,e.entry) add("Unload",.UNLOAD);
        if id==20 && inv_ride add("Refuel Vehicle",.REFUEL,walk_abs(net_vehicle.speed)<0.5);
        else if id==21 || id==22 { if e.kind==.MED add("Use",.USE); }
        else if id==29 { if inv_solo add("Use",.USE); }
        else if id>=55 && id<=57 { if f.nock!=id-55 add("Nock",.NOCK); }
        else if grenade(id) && !inv_ride && !(e.kind==.CELL && cell_active(f)==e.entry) add("Equip",.EQUIP);
        if inv_ride { if inv_solo add("Move",.MOVE); } else add("Drop",.DROP);
        if (e.kind==.SPARE && (!inv_ride || (inv_solo && (armor(id) || weapon)))) || (!inv_ride && e.kind==.CELL && weapon && cell_active(f)!=e.entry) add("Equip",.EQUIP);
        // Skin puts the main menu's choice on this item, in a car too.
        if inv_solo && id<60 && item_looks[id] && e.condition>=1000 && e.condition/1000!=inventory_finish(f,id,0)/1000 add("Skin",.SKIN);
    }
    if !m.count return;
    ui_play(.MENU); m.on=true; m.e=e.*; m.x=car_min(x,1500-INV_MENU_W); m.y=car_min(y,1050-cast(float)m.count*INV_ROW);
}
inv_run :: (row:int) {
    m:=*inv_menu; m.on=false; if row<0 || row>=m.count || !m.rows[row].on || inv_busy() return;
    e:=m.e; id:=e.item; spare,cell:u32; if e.kind==.SPARE spare=e.entry; if e.kind==.CELL cell=e.entry;
    if m.rows[row].act=={
        case .LOOT; #through; case .MOVE; inv_move(*e);
        case .DROP; if e.count>1 && inv_drag.all inv_split_open(e,m.x,m.y); else inv_move(*e,1);
        case .WEAR; inv_ask(inv_swap(e)); ui_play(.EQUIP);
        case .REFUEL; q:u32=1; if e.kind==.CARGO q=21; inv_reset(); inv_ask(.{0,q,0,20,0,6});
        case .SHRED; if e.kind==.LOOT inv_ask(.{e.source,0,0,id,e.entry,SHRED_OP}); else if e.kind==.CARGO inv_ask(.{0,1,0,id,e.entry,SHRED_OP}); else inv_ask(.{0,0,0,id,spare,SHRED_OP}); ui_play(.SHRED);
        case .UNLOAD; inv_ask(.{0,1,0,id,cell,8});
        case .NOCK; inv_ask(.{0,0,0,id,0,9});
        case .SKIN; inv_ask(.{0,cell,0,id,spare,SKIN_OP}); ui_play(.EQUIP);
        case .USE; if inv_ride inv_reset(); if id==21 net_actions.bandage=true; else if id==22 net_actions.kit=true; else inv_ask(.{0,0,0,id,0,GEL_OP});
        case .EQUIP;
            f:=*net_combat;
            if cell net_actions.slot=cell;
            else if spare {
                // A full rack swaps with the weapon in hand, or the first slot.
                to:u32; if inventory_weapon(id) && f.cells[0] && f.cells[1] && f.cells[2] { to=cell_active(f); if to<1 || to>3 to=1; }
                inv_ask(.{0,to,0,id,spare,2});
            } else if id==16 && !inv_solo net_actions.equip_frag=true;
            else { to:u32; if inv_solo && !cell_find(f,0) to=1; inv_ask(.{0,to,0,id,0,9}); }
    }
}
inv_most :: (recipe:int)->int { if !inv_solo return 0; return cast(int)craft_most(*net_combat,recipe); }
inv_craft :: (recipe:int,n:int) { inv_ask(.{0,0,0,cast(u32)recipe+1,cast(u32)n,CRAFT_OP}); }
inv_step :: (d:int) { if !d return; inv_split.typing=false; inv_split.n=cast(u32)clamp(cast(int)inv_split.n+d,1,cast(int)inv_split.e.count); }
inv_wheel :: (up:bool) {
    if inv_menu.on || inv_drag.on return;
    if inv_split.on { inv_step(ifx up then 1 else -1); return; }
    if inv_side==.WORN return;
    s:=cast(int)inv_side; last:=(inv_total[s]-inv_visible(s)+3)/4*4; if last<=0 return;
    next:=clamp(inv_scroll[s]+(ifx up then -4 else 4),0,last); inv_index=clamp(inv_index+next-inv_scroll[s],0,inv_total[s]-1); inv_scroll[s]=next;
}
in_pack :: (x:float,y:float)->bool { return x>=25 && x<360 && y>=405 && y<775; }
// Where a dragged item would go. The cell is 0 without one, and false
// rejects the place instead of falling back to a plain transfer.
inv_target :: (e:*Inv_Cell,x:float,y:float)->ok:bool,command:Loot_Command,cell:int {
    c:Loot_Command; id:=e.item; weapon:=inventory_weapon(id); f:=*net_combat;
    // Riders arrange their weapon slots as on foot. Of the rest they can put on a helmet or vest.
    if inv_ride && !(weapon || grenade(id)) {
        any,side,n:=inv_hit(x,y);
        if armor(id) && any && side==.WORN && n==inv_cell_of(id) {
            if e.kind==.SPARE return true,.{0,0,0,id,e.entry,2},n;
            if e.kind==.CARGO return true,.{1,1,0,id,e.entry,4},n;
        }
        return true,c,0;
    }
    // Free play keeps everything but guns in one place.
    if !inv_solo && !weapon return true,c,0;
    any,side,n:=inv_hit(x,y); if !any { side=.CARRY; n=0; } worn:=any && side==.WORN;
    if id==21 || id==22 {
        if worn {
            if n!=cast(int)id-5 || e.kind==.MED return false,c,0;
            if e.kind==.LOOT return true,.{e.source,e.count,1,id,e.entry,0},n;
            return true,.{0,0,0,id,0,MED_OP},n;
        }
        if in_pack(x,y) { if e.kind==.LOOT return true,.{e.source,e.count,TO_PACK,id,e.entry,0},0; if e.kind==.MED return true,.{0,0,0,id,1,MED_OP},0; }
        return true,c,0;
    }
    if !inventory_gear(id) && !grenade(id) return true,c,0;
    if worn {
        if (weapon || grenade(id)) && n>=4 && n<=6 {
            to:=cast(u32)n-3;
            if e.kind==.LOOT return true,.{e.source,e.count,to,id,e.entry,0},n;
            if e.kind==.CARGO return true,.{0,e.count,to,id,e.entry,4},n;
            if e.kind==.CELL return true,.{0,0,0,e.entry,to,CELL_OP},n;
            if grenade(id) return true,.{0,to,0,id,0,9},n;
            return true,.{0,to,0,id,e.entry,2},n;
        }
        if e.kind==.LOOT && n==inv_cell_of(id) && worn_over(f,id) return true,inv_swap(e.*),n;
        if e.kind==.SPARE && n==inv_cell_of(id) return true,.{0,0,0,id,e.entry,2},n;
    } else if in_pack(x,y) && e.kind!=.SPARE {
        if e.kind==.LOOT { if grenade(id) && (inv_drag.one || inv_drag.all) return true,c,0; return true,.{e.source,e.count,TO_PACK,id,e.entry,0},0; }
        if grenade(id) && e.kind!=.CELL return true,c,0;
        if e.kind==.CARGO return true,.{0,1,TO_PACK,id,e.entry,4},0;
        cell:u32; if e.kind==.CELL cell=e.entry; return true,.{0,1,0,id,cell,7},0;
    }
    return true,c,0;
}
// On now, and the worn piece stays where this one was.
inv_swap :: (e:Inv_Cell)->Loot_Command { return .{e.source,1,TO_BODY,e.item,e.entry,0}; }
inv_cell_of :: (id:u32)->int {
    if id=={ case 11; #through; case 42; #through; case 37; return 2; case 14; #through; case 15; return 8; case 12; #through; case 13; return 11; case 24; return 15;
        case 30; #through; case 31; return 7; case 32; return 13; case 33; return 1; case 34; #through; case 58; #through; case 59; return 14; case 35; return 3; case 36; return 9; }
    return 0;
}
inv_split_at :: (px:float,py:float)->Inv_Button {
    x:=px-inv_split.x; y:=py-inv_split.y; if x<0 || x>164 return .NONE;
    if x>=100 && x<150 && y>=2 && y<40 return ifx y<21 then Inv_Button.UP else .DOWN;
    if y>=50 && y<75 return .SPLIT; if y>=81 && y<106 return .CANCEL; return .NONE;
}
RECIPE_X :: 751.0; RECIPE_Y :: 176.0; RECIPE_STEP :: 79.0; // the column of recipes
inv_point :: (x:float,y:float,press:bool,left:bool,select:bool,use:bool,use_held:bool,ctrl:bool,shift:bool) {
    f:=*net_combat; moved:=x!=inv_x || y!=inv_y; inv_x=x; inv_y=y;
    if inv_menu.on || inv_drag.on {
        old:=ifx inv_menu.on then inv_menu.e else inv_drag.e; now_there:=inv_at(inv_side,inv_index);
        if !now_there || !inv_same(now_there,*old) { inv_menu.on=false; inv_drag.on=false; return; }
    }
    free:=!inv_menu.on && !inv_split.on && !inv_drag.on;
    inv_over_button=.NONE;
    if select inv_menu.on=false;
    over:= -1; list:=RECIPES; if free && near_to(x,RECIPE_X,37) for i:0..list.count-1 if near_to(y,RECIPE_Y+cast(float)i*RECIPE_STEP,35) over=i;
    if inv_recipe_over!=over { inv_recipe_over=over; inv_over_time=time; }
    if inv_menu.on {
        m:=*inv_menu; n:=cast(int)((y-m.y-6)/INV_ROW); if y<m.y+6 n= -1; row:=n>=0 && n<m.count && x>=m.x && x<m.x+INV_MENU_W;
        if moved { m.focus= -1; if row m.focus=n; }
        inv_drag.all=shift;
        if press { if !row n= -1; inv_run(n); } else if use inv_run(ifx m.focus<0 then 0 else m.focus);
        return;
    }
    if inv_split.on {
        inv_over_button=inv_split_at(x,y); b:=ifx press then inv_over_button else Inv_Button.NONE; if use b=.SPLIT;
        if b=={ case .UP; inv_step(1); case .DOWN; inv_step(-1); case .SPLIT; if inv_split.n { e:=inv_split.e; inv_move(*e,inv_split.n); inv_split.on=false; } else ui_play(.NOTICE); case .CANCEL; inv_split.on=false; }
        if select inv_split.on=false;
        return;
    }
    if inv_drag.on {
        d:=*inv_drag; if walk_abs(x-d.x)+walk_abs(y-d.y)>8 d.moved=true;
        ok:=true; c:Loot_Command; d.target=0; if d.moved { ok,c,d.target=inv_target(*d.e,x,y); }
        if left return;
        e:=d.e; one:u32; if d.one one=1; d.on=false;
        loot:=x>=360 && x<=700 && y>=405 && y<775; controls:=y<84 || y>930; from:=e.kind==.LOOT;
        go:=false;
        if !d.moved {
            bare:=armor(e.item) && !worn_over(f,e.item); // a click puts it on
            if bare && e.kind==.CARGO inv_ask(.{1,1,0,e.item,e.entry,4});
            else if from || e.kind==.CARGO inv_move(*e,one);
            else if bare && e.kind==.SPARE inv_ask(.{0,0,0,e.item,e.entry,2});
        }
        else if c.op || c.take || c.drop inv_ask(c);
        else if inv_ride go=y>=405 && y<775 && ifx e.kind==.CARGO then x>=25 && x<360 else loot;
        else if ok && !controls go=ifx from then x<360 || y<360 else loot || x>700;
        if go { if d.all && e.count>1 inv_split_open(e,x,y); else inv_move(*e,one); }
        any,side,n:=inv_hit(x,y); inv_focused=any; inv_by_key=false; if any { inv_side=side; inv_index=n; }
        return;
    }
    if over>=0 { // left or Interact makes one, right as many as there are parts for. A click during the work ends it
        if moved || press || select { inv_focused=false; inv_by_key=false; inv_chosen.on=false; }
        if !inv_solo || inv_busy() || !(press || select || use) return;
        if f.work_left { if f.work_recipe inv_ask(.{0,0,0,0,0,HALT_OP}); return; }
        most:=inv_most(over); inv_craft(over,ifx select && most then most else 1); return; // without parts the server says so
    }
    if inv_parts() && near_to(y,458,36) && x>=371 && x<667 {
        inv_focused=false; i:=cast(u32)((x-371)/74);
        if press && !(net_cargo.parts&(cast(u32)1<<i)) inv_ask(.{0,2,0,38+i,0,5}); // a mounted part stays where it is
        return;
    }
    if use { e:=inv_at(inv_side,inv_index); if e && (e.kind==.LOOT || e.kind==.CARGO || inv_parts()) inv_move(e); return; }
    if !moved && !press && !select return;
    any,side,n:=inv_hit(x,y); inv_focused=any; inv_by_key=false; if press || select inv_chosen.on=false;
    if !any return;
    inv_side=side; inv_index=n; e:=inv_at(side,n);
    if (press || select) && (e.item || e.text) inv_chosen=.{side,n,e.item,true,time};
    if e.item && press && (!inv_ride || inv_solo) inv_drag=.{true,false,ctrl,shift,x,y,e.*,0};
    else if e.item && select && !inv_busy() inv_menu_open(e,x,y);
}
inv_control :: (tab:bool,escape:bool,confirm:bool,left:bool,right:bool,x:float,y:float,ctrl:bool=false,shift:bool=false)->bool {
    toggle:=tab && !inv_tab; close:=escape && !inv_escape;
    select:=right && !inv_right; press:=left && !inv_left; use:=confirm && !inv_confirm;
    inv_tab=tab; inv_escape=escape; inv_left=left; inv_right=right; inv_confirm=confirm;
    if !left && !right inv_suppress=false;
    f:=*net_combat;
    if !f.crate inv_crate=0;
    else if !f.crate_ticks && inv_crate!=f.crate { inv_crate=f.crate; if !inv_open bag_prompt=inv_crate; }
    if bag_prompt && f.hp>0 {
        inv_show(bag_prompt); bag_prompt=0;
        net_actions.interact=false; net_vehicle_input.interact=false; return true;
    }
    if !inv_open && !toggle return false;
    if toggle || close || f.hp<=0 {
        if close && inv_menu.on { inv_menu.on=false; return true; }
        opening:=toggle && !inv_open && f.hp>0;
        inv_close(); inv_suppress=left || right; if opening inv_show(0);
        pending:=net_actions.equip_frag;
        net_actions=.{}; net_vehicle_input=.{};
        net_actions.equip_frag=pending;
        return true;
    }
    inv_refresh();
    if inv_ride!=vehicle_seated(net_id) || (inv_bag && !inv_total[1]) { inv_reset(); inv_suppress=left || right; return true; }
    if f.throw_tick { inv_menu.on=false; inv_drag.on=false; inv_split.on=false; return true; }
    inv_point(x,y,press,left,select,use,confirm,ctrl,shift);
    return true;
}
inv_wear :: (e:*Inv_Cell)->float { // what is left of armor, or -1
    c:=cast(float)(e.condition%1000); if !e.item return -1;
    if e.item==11 || e.item==42 return ifx c>0 then c/4 else 1; if e.item==14 || e.item==15 return ifx c>0 then c/cast(float)((e.item-13)*25) else 1;
    return -1;
}
// The server's answers show for two seconds, in the panel or on the display.
inv_notice :: ()->string { if time<inv_said_until return inv_said_text; none:string; return none; }
inv_said_store:[96]u8;
inv_notice_tick :: () {
    f:=*net_combat; if inv_said_life!=f.life { inv_said_life=f.life; inv_said=f.notice; inv_said_until=0; inv_got_until=0; inv_got_count=0; return; }
    if inv_said==f.notice return; inv_said=f.notice;
    n:=f.notice&16383; item:=(f.notice>>14)&63; if item>59 return; what:=cast(Note)((f.notice>>20)&255);
    if what==.GOT {
        inv_got_item=item; inv_got_until=time+2; count:=n; if !count count=1;
        if net_round.active { if inv_got_count<inv_got_list.count inv_got_count+=1; for < i:1..inv_got_count-1 inv_got_list[i]=inv_got_list[i-1]; inv_got_list[0]=.{item,count,time}; return; }
        ammo:=(item>=6 && item<=10) || (item>=46 && item<=48); text:=ITEM_NAMES[item]; if ammo text=tprint("%   +%",text,count); else if count>1 text=tprint("%   x%",text,count);
        inv_said_text.data=inv_said_store.data; inv_said_text.count=0; for text if it_index<inv_said_store.count { inv_said_store[it_index]=it; inv_said_text.count+=1; } inv_said_until=time+2; return;
    }
    s:="Unavailable";
    if what=={
        case .NONE; return;
        case .SPACE; s="Not enough space"; case .BUSY; s="Already busy"; case .INGREDIENTS; s="Missing ingredients"; case .SHREDDED; s="Already shredded";
        case .SHRED_SPACE; s="Not enough space after shredding"; case .SHRED_BUSY; s="Cannot shred this now"; case .CANCELLED; s=ifx item==1 then "Shredding cancelled" else "Crafting cancelled";
        case .NO_EQUIP; s="Cannot equip now"; case .PICK_SLOT; s="Drag to a primary slot"; case .GUN_SLOT; s="Drag to a weapon slot"; case .NO_DROP; s="Cannot drop this now"; case .NO_STORE; s="Cannot store this now";
        case .NO_UNLOAD; s="Cannot unload now"; case .EMPTY; s="Already empty"; case .WORN; s="Already equipped"; case .NO_SWAP; s="Cannot swap this weapon now";
        case .NO_TRANSFER; s="Cannot transfer now"; case .CAR_FULL; s="Vehicle interior full"; case .NO_PART; s="Component needed"; case .NO_ROOM; s="No room to drop";
        case .REPORTED; if n && n<=NET_SLOTS s=tprint("Report logged for %",text_of(net_names[n-1])); case .NO_REPORT; s="Aim at a visible player";
        case .CRAFTED; s=tprint("Crafted %",ITEM_NAMES[item]); case .GAINED; s=tprint("+% %",n,ITEM_NAMES[item]);
    }
    inv_said_text.data=inv_said_store.data; inv_said_text.count=0; for s if it_index<inv_said_store.count { inv_said_store[it_index]=it; inv_said_text.count+=1; }
    inv_said_until=time+2; if what!=.GAINED ui_play(.NOTICE); // tearing up has its own sound
}
//
// What it looks like
//

// One line about each item
ITEM_LINES :: string.["What somebody left behind.","A light rifle that stays on target.","Settles things across a room.","Heavy rounds, quickly, from far enough.","Stops people, and engines.","One careful shot, through a scope.",
    "For the AR-15.","For the shotgun, and for explosive arrows.","For the AK-47.","For the .44 Magnum.","For the hunting rifle.",
    "Takes a bullet meant for the head.","Room for a day.","Room for a campaign.","Scrap, fabric and hope. Better than a shirt.","Plates that stop most of it.",
    "Throw it, and be elsewhere.","Burns where it breaks.","Fills a room with something nobody can breathe.","A cloud to cross the road in.","A quarter of a tank.","Closes wounds and brings a little back.","Brings back most of it, over a while.","Fell from the plane.",
    "A few more pockets.","Two make a bandage.","Holds anything to anything.","What is left of a helmet. Good for a vest.","Strong cloth out of a big pack. Good for a vest.","Stops the bleeding at once.","Looks like a bush, if you lie still.",
    "Has a pocket. Can be torn into cloth.","Has pockets. Can be torn into cloth.","Warm hands.","Made for work.","Hides the lower half.","Against the sun.","Against the rain.","Cars want one.","Cars want these, too.","To see the road at night. And to be seen.","The offroader goes faster with it.",
    "Made for the road, and good against one bullet.","Heavy, slow and sure.","Small and quick.","Fifteen quiet arguments.","For the M1911A1.","For the R380.","For the M9.","Starts any engine that has its parts.",
    "Sticks, cord and patience.","Somebody made it well.","Fast, flat and silent.","Quiet.","Loud, for a blade.","Comes back, if you go and get it.","Goes off where it lands.","Sets fire to what it hits.","Made for running.","Made for running, and quiet."];
inv_name :: (i:int)->string { if i==TEXT_FISTS return "Fists"; if i==TEXT_BINOCULARS return "Binoculars"; if i==13 && net_round.training return "Admin backpack"; if i<0 || i>=60 return ""; names:=ITEM_NAMES; return names[i]; }
inv_line_of :: (i:int)->string { if i==TEXT_FISTS return "Always with you."; if i==TEXT_BINOCULARS return "Eight times closer."; if i<0 || i>=60 return ""; lines:=ITEM_LINES; return lines[i]; }
TEXT_FISTS :: 60; TEXT_BINOCULARS :: 61;

inv_cell_draw :: (e:*Inv_Cell,x:float,y:float,over:bool,chosen:bool,lit:bool) {
    filled:=e.item!=0 || e.text!=0;
    box(x-36,y-33,72,66,ifx filled then PLATE else faint(INK,0.5));
    if lit frame_box(x-36,y-33,72,66,3,GREEN); else if over frame_box(x-36,y-33,72,66,2,ROAD); else if chosen frame_box(x-36,y-33,72,66,2,CREAM);
    if e.item item_icon(e.item,x,y-2,58); else if e.art==2 icon(ICON_BINOCULARS,x,y-2,58); else if e.art==1 word("FISTS",x,y,17,CREAM,0.5); else if e.slot item_icon(cast(u32)e.slot,x,y,44,0.16);
    if e.locked word("?",x+22,y-18,20,ROAD,0.5);
    if e.qty word(tprint("%",e.qty),x+32,y+22,16,CREAM,1);
    if e.key word(key_for(ACTION_NAMES[e.key-1]),x-32,y-22,13,ROAD);
    left:=inv_wear(e); if left>=0 { box(x-32,y+28,64,3,faint(CREAM,0.2)); box(x-32,y+28,64*clamp(left,0,1),3,ifx left<0.35 then RED else GREEN); }
}
inv_grid :: (side:int,title:string) {
    x0,y0:=inv_position(side,0); rows:=inv_visible(side)/4;
    word(title,x0-36,y0-52,20,ROAD);
    for i:0..inv_visible(side)-1 {
        x,y:=inv_position(side,i); n:=i+inv_scroll[side]; empty:Inv_Cell; e:=*empty; if n<inv_total[side] e=*inv_rows[side][n];
        inv_cell_draw(e,x,y,inv_focused && cast(int)inv_side==side && inv_index==n && n<inv_total[side],inv_chosen.on && cast(int)inv_chosen.side==side && inv_chosen.n==n,false);
    }
    last:=(inv_total[side]-inv_visible(side)+3)/4*4; if last<=0 return;
    tall:=cast(float)rows*69; part:=cast(float)inv_visible(side)/cast(float)inv_total[side];
    box(x0+4*74-33,y0-33,4,tall,faint(INK,0.6)); box(x0+4*74-33,y0-33+(tall*(1-part))*cast(float)inv_scroll[side]/cast(float)last,4,tall*part,ROAD);
}
inv_menu_back :: (x:float,y:float,h:float) { box(x,y,INV_MENU_W,h,faint(INK,0.96)); box(x,y,INV_MENU_W,2,ROAD); }
inv_row_draw :: (text:string,x:float,y:float,over:bool,on:bool) { if over box(x+4,y-12,INV_MENU_W-8,24,faint(ROAD,0.35)); word(text,x+14,y,17,ifx on then CREAM else faint(CREAM,0.35)); }

inv_draw :: () {
    if !inv_open return;
    inv_refresh(); f:=*net_combat;
    ui_space(1,0,0); box(0,0,screen.x,screen.y,.{0.02,0.05,0.06,0.45});
    ui_space(ui_fit(),0,0);
    card(30,62,700,712,0.55);
    word("YOU",44,98,24,CREAM); load:=inventory_load(f); most:=inventory_capacity(f);
    free:=!inv_menu.on && !inv_split.on; shown:*Inv_Cell;
    if free {
        picked:*Inv_Cell; if inv_chosen.on picked=inv_at(inv_chosen.side,inv_chosen.n); shown=picked;
        if inv_focused { shown=inv_at(inv_side,inv_index); if !shown || !(shown.item || shown.text) shown=picked; }
    }
    for i:1..18 inv_cell_draw(*inv_worn[i],inv_worn[i].x,inv_worn[i].y,inv_focused && inv_side==.WORN && inv_index==i,inv_chosen.on && inv_chosen.side==.WORN && inv_chosen.n==i,inv_drag.on && inv_drag.moved && inv_drag.target==i);
    inv_grid(0,"CARRYING"); title:="NEAR YOU"; if inv_parts() title="IN THE CAR"; else if inv_bag title="IN THE BAG";
    if inv_parts() {
        word("PARTS",372,400,20,ROAD); names:=string.["Battery","Plugs","Lights","Turbo"];
        for i:0..3 { x:=408+74*cast(float)i; there:=(net_cargo.parts&(cast(u32)1<<cast(u32)i))!=0; box(x-36,425,72,66,PLATE); item_icon(38+cast(u32)i,x,458,54,ifx there then 1.0 else 0.22); frame_box(x-36,425,72,66,2,faint(ifx there then GREEN else RED,0.7)); word(names[i],x,502,13,FADED,0.5); }
    }
    inv_grid(1,title);
    if !(net_round.training && f.stash.pack==2) {
        full:=clamp(cast(float)load/cast(float)max(cast(int)most,1),0,1); word(tprint("% of %",load,most),344,399,16,ifx load>most then RED else FADED,1);
        box(48,411,296,4,faint(CREAM,0.15)); box(48,411,296*full,4,ifx full>0.95 then RED else ROAD);
    }

    if inv_solo {
        card(RECIPE_X-48,62,96,712,0.55); word("MAKE",RECIPE_X,98,18,CREAM,0.5); list:=RECIPES;
        for i:0..list.count-1 {
            y:=RECIPE_Y+cast(float)i*RECIPE_STEP; can:=inv_most(i); over:=inv_recipe_over==i;
            box(RECIPE_X-37,y-35,74,70,PLATE); item_icon(list[i].item,RECIPE_X,y,58,ifx can then 1.0 else 0.28);
            if over frame_box(RECIPE_X-37,y-35,74,70,2,ROAD); if can word(tprint("%",cast(u32)can*list[i].made),RECIPE_X+32,y+23,16,CREAM,1);
        }
    }
    if inv_recipe_over>=0 {
        list:=RECIPES; r:=*list[inv_recipe_over]; y:=RECIPE_Y+cast(float)inv_recipe_over*RECIPE_STEP-35; card(812,y,330,190,0.94);
        word(inv_name(cast(int)r.item),828,y+26,22,CREAM,0,300); at:=y+60;
        for p:r.parts if p.item { have:=inventory_count(f,p.item); item_icon(p.item,842,at,30); word(inv_name(cast(int)p.item),866,at,17,FADED,0,190); word(tprint("% / %",have,p.count),1126,at,17,ifx have<p.count then RED else GREEN,1); at+=30; }
        word(ifx f.work_left then "Click to stop" else "Click: one   Right click: all",828,y+174,14,FADED);
    } else if shown {
        id:=cast(int)shown.item; if !id id=shown.text; card(820,62,330,236,0.94);
        if shown.item item_icon(shown.item,1094,122,90); else if id==TEXT_BINOCULARS icon(ICON_BINOCULARS,1094,122,90);
        word(inv_name(id),836,92,24,CREAM,0,200); at:=words(inv_line_of(id),836,128,17,200,FADED)+140; if at<196 at=196;
        if shown.item {
            weight:=inventory_weight(shown.item)*shown.count; if weight { word("Bulk",836,at,16,FADED); word(tprint("%",weight),1134,at,16,CREAM,1); at+=26; }
            n:=gun_number(shown.item); if shown.kind==.CELL && n && !gun_blade(n) { word("Loaded",836,at,16,FADED); word(tprint("%",cell_loaded(f,shown.entry)),1134,at,16,CREAM,1); at+=26; }
            left:=inv_wear(shown); if left>=0 { word("Condition",836,at,16,FADED); word(tprint("%",cast(int)(left*100+0.5)),1134,at,16,ifx left<0.35 then RED else GREEN,1); }
        }
    }
    if f.work_left { total:=cast(float)(ifx f.work_recipe then CRAFT_TICKS else SHRED_TICKS); part:=1-cast(float)f.work_left/total; card(820,700,330,56,0.94); word(ifx f.work_recipe then "Making" else "Tearing up",836,720,17); box(836,738,298,6,faint(CREAM,0.15)); box(836,738,298*part,6,ROAD); }
    word("Drag to move   Click to take or drop   Right click for more   Ctrl one   Shift some",44,800,16,FADED);
    text:=inv_notice(); if !text.count && inv_got_until>time text=inv_name(cast(int)inv_got_item);
    if text.count { w:=word_width(text,20)+40; card(380-w*0.5,818,w,40,0.94); word(text,380,839,20,CREAM,0.5); }

    if inv_menu.on { m:=*inv_menu; inv_menu_back(m.x,m.y,cast(float)m.count*INV_ROW+12); for i:0..m.count-1 inv_row_draw(m.rows[i].name,m.x,m.y+18+cast(float)i*INV_ROW,m.focus==i && m.rows[i].on,m.rows[i].on); }
    if inv_split.on {
        s:=*inv_split; inv_menu_back(s.x,s.y,114); word(tprint("%",s.n),s.x+56,s.y+22,26,CREAM,0.5);
        word("+",s.x+125,s.y+12,20,ifx inv_over_button==.UP then ROAD else CREAM,0.5); word("-",s.x+125,s.y+31,20,ifx inv_over_button==.DOWN then ROAD else CREAM,0.5);
        inv_row_draw(ifx inv_ride then "Move" else (ifx s.e.kind==.LOOT then "Take" else "Drop"),s.x,s.y+63,inv_over_button==.SPLIT,true); inv_row_draw("Cancel",s.x,s.y+94,inv_over_button==.CANCEL,true);
    }
    if inv_drag.on && inv_drag.moved && inv_drag.e.item item_icon(inv_drag.e.item,inv_x,inv_y,64,0.9);
}
