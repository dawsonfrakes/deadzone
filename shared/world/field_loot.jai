//
// What lies about in the houses
//
// A building has places for guns, gear, ammunition, medicine and small things. What lies where comes out of these lists
// of chances, always the same, and then each match mixes it: field_shuffle. Guns have two cartons beside them, bows arrows.
//

field_taken:[2048]u32;           // a bit for each of them
field_drops:[65536]Frag_Drop;
field_items:[65536]u32;
field_near:[128]u32;
field_draw:[4096]u32;
field_near_count,field_draw_count:int;
field_loaded:bool;
field_count:int; field_from:int;
field_index:[240000]u16;
field_cells:[65536]u16;          // squares of 64 m
field_next:[65536]u16;
// What each spot can hold. Guns and bows keep the boxes and arrows beside them.
Field_Kind :: enum u8 { BESIDE; LONG; PISTOL; BOW; LOOSE; FIXED; }
field_plain:[65536]u8;           // the item as the lists gave it
field_building:[65536]u16;
field_kind:[65536]Field_Kind;
field_order:[65536]u16;          // spots by kind, for the shuffle
field_kind_first:[7]int;
field_seed:u32;                  // of the layout in place, 0 for that of the lists
field_vests:[65536]bool;

Field_Chance :: struct { item,part:u32; }
FIELD_GUNS  :: Field_Chance.[.{1,24},.{2,20},.{3,18},.{5,3},.{4,6},.{43,9},.{44,7},.{45,9},.{50,2},.{51,1},.{52,1}];
FIELD_GEAR  :: Field_Chance.[.{11,20},.{42,14},.{12,14},.{13,13},.{24,8},.{15,7},.{58,10},.{59,4},.{28,6},.{30,1}];
FIELD_AMMO  :: Field_Chance.[.{6,28},.{7,18},.{8,22},.{9,8},.{10,5},.{46,7},.{47,5},.{48,7}];
FIELD_CARE  :: Field_Chance.[.{21,60},.{22,28},.{29,12}];
FIELD_SMALL :: Field_Chance.[.{16,8},.{17,8},.{18,7},.{19,8},.{26,16},.{25,8},.{27,6},.{20,8},.{38,5},.{39,5},.{40,4},.{41,4},.{55,5},.{56,1},.{57,1}];

field_pick :: (list:[]Field_Chance,seed:*int)->u32 {
    total:u32; for list total+=it.part;
    at:=cast(u32)(round_roll(seed)*cast(float64)total);
    for list { if at<it.part return it.item; at-=it.part; }
    return list[0].item;
}
field_stack :: (item:u32)->u32 {
    if item==6 || item==8 return 30;
    if item==7 || item==9 return 6;
    if item==10 return 5;
    if item==46 || item==47 return 7;
    if item==48 return 15;
    if item==55 return 10;
    if item==56 || item==57 return 3;
    return 1;
}
field_add :: (id:u32,item:u32,x:float,y:float,z:float,yaw:float,kind:Field_Kind=.BESIDE,building:u32=0)->bool {
    if field_count>=65535 || id<200000 || id>=440000 || field_index[id-200000] return false;
    i:=field_count; field_count+=1;
    d:=*field_drops[i]; d.*=.{x,y+0.003,z,yaw,id,field_stack(item)};
    field_plain[i]=cast(u8)item; field_kind[i]=kind; field_building[i]=cast(u16)building;
    field_items[i]=item; field_index[id-200000]=cast(u16)field_count;
    cell:=(grid(d.z,64)+128)*256+grid(d.x,64)+128;
    field_next[i]=field_cells[cell]; field_cells[cell]=cast(u16)field_count;
    return true;
}
// The floor or shelf a little below, or the same height
field_rest :: (x:float,y:float,z:float)->float {
    best:float=1; from:V3=.[x,y+0.12,z]; d:V3=.[0,-1.4,0]; w:=land_line(from,d);
    while land_next(*w,best) for i:0..land_list_count-1 {
        f:=*land_faces[land_list[i]]; t:=cover_fraction(from,d,f.a,f.b,f.c);
        if t<best best=t;
    }
    return ifx best<1 then from[1]+d[1]*best else y;
}
// A little aside, on this side of the walls
field_beside :: (x:float,y:float,z:float,dx:float,dz:float)->float,float,float {
    if covered(.[x,y+0.1,z],.[dx*1.3,0,dz*1.3]) return x+dx*0.3,y,z+dz*0.3;
    return x+dx,field_rest(x+dx,y,z+dz),z+dz;
}
field_open :: ()->bool {
    for *word:field_taken word.*=0;
    if field_loaded return true;
    offsets:=[2]float.[.[0.25,-0.45],.[0.24,-0.47],.[0.23,-0.39],.[-0.17,0.25],.[0.26,-0.53]]; // of the cartons, by gun
    seed:=7129; row:u32;
    for i:0..place_count-1 {
        p:=*places[i]; k:=*kinds[p.kind]; home:=cast(u32)i+1;
        for j:cast(int)k.first_spot..cast(int)k.first_spot+k.spots-1 {
            s:=*kind_spots[j]; at:=place_point(p,.[s.x,s.y,s.z]); x:=at[0]; y:=at[1]; z:=at[2]; row+=1; id:=200000+row*2; if id>=400000 break i;
            yaw:=p.yaw+0.5*cast(float)(round_roll(*seed)-0.5); item:u32;
            if s.kind=={
                case 1; item=field_pick(FIELD_GUNS,*seed);
                case 2; item=field_pick(FIELD_GEAR,*seed);
                case 3; item=field_pick(FIELD_AMMO,*seed);
                case 4; item=field_pick(FIELD_CARE,*seed);
                case;   item=field_pick(FIELD_SMALL,*seed);
            }
            if item==15 { if field_vests[home] item=11; field_vests[home]=true; } // one in a building at most
            kind:Field_Kind=.LOOSE;
            if item==1 || item==2 || item==3 || item==5 kind=.LONG; else if item==4 || (item>=43 && item<=45) kind=.PISTOL;
            else if item>=50 && item<=52 kind=.BOW; else if loot_height(item)>0.25 kind=.FIXED; // a fuel can fits no shelf
            if !field_add(id,item,x,y,z,yaw,kind,home) break i;
            cs:=cos(yaw); sn:=sin(yaw);
            if kind==.BOW { a,b,c:=field_beside(x,y,z,0.18*cs,-0.18*sn); field_add(id+1,55,a,b,c,yaw); }
            else if kind==.LONG || kind==.PISTOL {
                slot:=cast(int)item; ammo:=item+5; if item>=43 { slot=4; ammo=item+3; }
                u:=offsets[slot-1][0]; v:=offsets[slot-1][1]; dx:=u*cs+v*sn; dz:=v*cs-u*sn; turn:=yaw;
                if slot==2 || slot==5 turn+=cast(float)1.5707963;
                a,b,c:=field_beside(x,y,z,dx,dz);   field_add(id+1,ammo,a,b,c,turn);
                a,b,c=field_beside(x,y,z,-dx,-dz);  field_add(400000+row,ammo,a,b,c,turn);
            }
        }
    }
    n:=0; for kind:0..5 { field_kind_first[kind]=n; for i:0..field_count-1 if cast(int)field_kind[i]==kind { field_order[n]=cast(u16)i; n+=1; } }
    field_kind_first[6]=n;
    field_loaded=true;
    return true;
}
// Every match lays the same things out differently. The spots stay and only
// what lies on them moves, so the map holds as much of everything as before. The
// server picks the seed and Round_State carries it. Whole numbers only, so all
// machines get the same layout. A gun spot always has a gun.
field_shuffle :: (seed:u32) {
    if !field_loaded || seed==field_seed return;
    field_seed=seed; for i:0..field_count-1 field_items[i]=field_plain[i];
    if seed {
        state:=cast(u64)seed*0x1e3779b97f4a7c15|1;
        roll :: (state:*u64,n:int)->int { s:=state.*; s^=s<<13; s^=s>>7; s^=s<<17; state.*=s; return cast(int)((s>>33)%cast(u64)n); }
        for 1..8 roll(*state,1);
        for kind:cast(int)Field_Kind.LONG..cast(int)Field_Kind.LOOSE {
            spots:=field_order.data+field_kind_first[kind]; n:=field_kind_first[kind+1]-field_kind_first[kind];
            for < k:1..n-1 { a:=cast(int)spots[k]; b:=cast(int)spots[roll(*state,k+1)]; item:=field_items[a]; field_items[a]=field_items[b]; field_items[b]=item; }
        }
        // A building still has one vest at most. A second goes elsewhere.
        for *v:field_vests v.*=false;
        spots:=field_order.data+field_kind_first[Field_Kind.LOOSE]; n:=field_kind_first[cast(int)Field_Kind.LOOSE+1]-field_kind_first[Field_Kind.LOOSE];
        for k:0..n-1 {
            i:=cast(int)spots[k]; home:=field_building[i]; if field_items[i]!=15 || !home continue;
            if field_vests[home] field_items[i]=0; else field_vests[home]=true;
        }
        for k:0..n-1 {
            i:=cast(int)spots[k]; if field_items[i] continue;
            for 1..64 {
                j:=cast(int)spots[roll(*state,n)]; home:=field_building[j]; if !field_items[j] || field_items[j]==15 || !home || field_vests[home] continue;
                field_items[i]=field_items[j]; field_items[j]=15; field_vests[home]=true; break;
            }
            if !field_items[i] field_items[i]=15;
        }
    }
    for i:0..field_count-1 {
        item:=field_items[i]; kind:=field_kind[i]; d:=*field_drops[i];
        if kind==.LONG || kind==.PISTOL {
            ammo:=item+5; if item>=43 ammo=item+3;
            for 1..2 { field_items[i+it]=ammo; field_drops[i+it].count=field_stack(ammo); }
        }
        d.count=field_stack(item);
    }
}
field_take :: (i:int) {
    field_took(i);
    field_taken[i>>5]|=cast(u32)1<<(i&31);
}
field_restore :: () { for *w:field_taken w.*=0; }
field_available :: (i:int)->bool {
    return (field_taken[i>>5]&(cast(u32)1<<(i&31)))==0;
}
field_query :: (x:float,z:float,r:float,out:*u32,limit:int,p:*Walker=null)->int {
    if !field_loaded || !net_match.elimination || (net_round.active && net_round.phase<ROUND_LIVE) return 0;
    count:=0;
    for j:grid(z-r,64)..grid(z+r,64) for k:grid(x-r,64)..grid(x+r,64) {
        if j< -128 || j>=128 || k< -128 || k>=128 continue;
        at:=field_cells[(j+128)*256+k+128];
        while at {
            i:=cast(int)at-1; at=field_next[i];
            if !field_available(i) continue;
            d:=*field_drops[i];
            if walk_abs(d.x-x)>r || walk_abs(d.z-z)>r continue;
            if p && !loot_reach(p,d.x,d.y+loot_height(field_items[i])*0.55,d.z) continue;
            out[count]=cast(u32)i; count+=1;
            if count>=limit return count;
        }
    }
    return count;
}
field_nearby :: (p:*Walker) {
    field_near_count=field_query(p.x,p.z,HAND_REACH,field_near.data,field_near.count,p);
}
field_visible :: (x:float,z:float) {
    field_draw_count=field_query(x,z,48,field_draw.data,field_draw.count);
}
loot_height :: (item:u32)->float {
    heights:[60]float=.[0.404,0.07,0.07,0.07,0.07,0.07,0.165,0.075,0.165,0.165,0.075,0.16,0.17,0.18,0.11,0.168,
        0.14,0.345,0.13,0.135,0.374,0.12,0.14,0.585,0.061,0.067,0.065,0.042,0.067,0.249,0.032,0.032,
        0.086,0.047,0.23,0.035,0.036,0.035,0.238,0.031,0.151,0.205,0.223,0.07,0.07,0.07,0.165,0.165,
        0.165,0.023,0.045,0.043,0.070,0.019,0.024,0.045,0.045,0.045,0.216,0.12];
    if item>=heights.count return 0.14;
    return heights[item];
}
