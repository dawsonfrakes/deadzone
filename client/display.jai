//
// What the display is made of: a place to draw in, boxes, words and the sheet of icons. Everything is in the ink, cream
// and road red of the printed map.
//

INK   :: Vector4.{0.05,0.13,0.16,1};
CREAM :: Vector4.{0.97,0.92,0.80,1};
PLATE :: Vector4.{0.27,0.36,0.38,0.85};    // behind icons, most of which are dark
FADED :: Vector4.{0.72,0.70,0.62,1};
ROAD  :: Vector4.{0.95,0.60,0.20,1};
RED   :: Vector4.{0.84,0.24,0.15,1};
GREEN :: Vector4.{0.42,0.72,0.42,1};
BLUE  :: Vector4.{0.36,0.66,0.78,1};
faint :: (c:Vector4,a:float)->Vector4 { return .{c.x,c.y,c.z,c.w*a}; }
hex_color :: (c:u32)->Vector4 { return .{cast(float)((c>>16)&255)/255,cast(float)((c>>8)&255)/255,cast(float)(c&255)/255,1}; }

ui_scale,ui_x,ui_y: float;             // a point is this many pixels, and 0, 0 is here
ui_space :: (scale:float,x:float,y:float) { ui_scale=scale; ui_x=x; ui_y=y; }
// Right, left and middle of a 1920 x 1080 page that always fits
ui_fit   :: ()->float { return max(0.5,min(screen.x/1920,screen.y/1080)); }
ui_part  :: (x:float,y:float) { ui_space(ui_fit(),screen.x*x,screen.y*y); }

// x, y is the top left
box :: (x:float,y:float,w:float,h:float,color:Vector4) { draw_rectangle(ui_x+x*ui_scale,ui_y+y*ui_scale,w*ui_scale,h*ui_scale,color); }
// x, y is the middle
spot :: (x:float,y:float,size:float,color:Vector4) { box(x-size*0.5,y-size*0.5,size,size,color); }
card :: (x:float,y:float,w:float,h:float,alpha:float=0.78) { box(x,y,w,h,faint(INK,alpha)); box(x,y,w,2,faint(ROAD,alpha)); }
frame_box :: (x:float,y:float,w:float,h:float,line:float,color:Vector4) { box(x,y,w,line,color); box(x,y+h-line,w,line,color); box(x,y+line,line,h-2*line,color); box(x+w-line,y+line,line,h-2*line,color); }

word_width :: (text:string,size:float)->float { return text_width(text,size); }
// y is the middle of the capitals. part says which part of the words is at x: 0 the left end, 0.5 the middle, 1 the right end.
word :: (text:string,x:float,y:float,size:float,color:Vector4=CREAM,part:float=0,limit:float=0) {
    if !text.count return; s:=size; w:=word_width(text,s); if limit>0 && w>limit { s*=limit/w; w=limit; }
    a:=ui_x+(x-w*part)*ui_scale; b:=ui_y+(y-s*0.36)*ui_scale; d:=max(1,s*ui_scale/18);
    draw_text(text,a+d,b+d,s*ui_scale,.{0,0,0,color.w*0.7}); draw_text(text,a,b,s*ui_scale,color);
}
// Words on lines of this width. Returns the height.
words :: (text:string,x:float,y:float,size:float,width:float,color:Vector4)->float {
    from,last,i:=0; at:=y;
    while i<=text.count {
        if i==text.count || text[i]==32 {
            part:string; part.data=text.data+from; part.count=i-from;
            if last>from && word_width(part,size)>width { part.count=last-from; word(part,x,at,size,color); at+=size*1.45; from=last+1; }
            last=i;
        }
        i+=1;
    }
    rest:string; rest.data=text.data+from; rest.count=text.count-from; word(rest,x,at,size,color); return at+size*1.45-y;
}
// A ring, or a part of one, out of small squares. Angles go clockwise from the top.
ring :: (x:float,y:float,radius:float,size:float,color:Vector4,from:float=0,turn:float=6.283185) {
    n:=clamp(cast(int)(radius*abs(turn)/(size*0.8)),8,720);
    for i:0..n-1 { a:=from+turn*cast(float)i/cast(float)n; spot(x+radius*sin(a),y-radius*cos(a),size,color); }
}

// The sheet has ten icons in a row, in the order of .pack/icons.txt
icons_picture: s32;
ICON_BAG :: 12; ICON_BINOCULARS :: 15; ICON_ARROWS :: 11;
ITEM_ICONS :: u8.[12,50,56,33,39,36,6,7,3,5, 4,35,44,43,64,63,24,42,26,57, 25,13,41,60,45,22,61,51,23,27, 28,53,46,30,54,40,29,31,14,59, 32,62,34,47,48,49,1,0,2,21, 17,19,18,37,38,8,9,10,55,58];
icon :: (which:int,x:float,y:float,size:float,alpha:float=1) {
    col:=cast(float)(which%10)*160+4; row:=cast(float)(which/10)*160+4; s:=size*ui_scale;
    draw_picture(icons_picture,ui_x+x*ui_scale-s*0.5,ui_y+y*ui_scale-s*0.5,s,s,.{1,1,1,alpha},.{col/1600,row/1120},.{(col+152)/1600,(row+152)/1120});
}
item_icon :: (item:u32,x:float,y:float,size:float,alpha:float=1) { if item>=60 return; list:=ITEM_ICONS; icon(cast(int)list[item],x,y,size,alpha); }

Ui_Sound :: enum { DROP; MENU; EQUIP; SHRED; NOTICE; TAB; EMOTE; SELECT; CLOSE; }
ui_sounds: [9] s32;
ui_play :: (what:Ui_Sound) { s:=ui_sounds[what]; volume:float=0.45; if what==.TAB volume=0.18; if s>0 start_sound(s,volume,1,false); }
display_open :: () {
    icons_picture=find_picture("icons"); map_picture=find_picture("map");
    names:=string.["pickup_cloth_1","ui_open","equip_small_1","pickup_cloth_2","hover","hover","ui_click","ui_click","ui_open"];
    for names ui_sounds[it_index]=find_sound(tprint("%",it));
}
near_to :: (a:float,b:float,reach:float)->bool { return abs(a-b)<=reach; }
