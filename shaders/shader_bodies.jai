//
// Whatever hangs on bones
//

spun :: (q:Vector4,v:Vector3)->Vector3 { t:=cross(q.xyz,v)*2.0; return v+t*q.w+cross(q.xyz,t); }
body_surface :: (vertex:int,thing:int)->Surface {
    c:=card_body_corners[cast(int)card_body_order[vertex]]; b:=card_bodies[thing];
    o:=Vector3.{c.x,c.y,c.z}; n:=direction(c.normal); t:=direction(c.tangent); p,m,a:Vector3;
    for i:0..3 {
        w:=byte_of(c.weights,cast(u32)i); if w<=0 continue;
        j:=(c.joints>>(cast(u32)(i*8)))&255; bone:=card_bones[cast(int)(b.bone+j)];
        p+=(spun(bone.turn,o)+bone.at.xyz)*w; m+=spun(bone.turn,n)*w; a+=spun(bone.turn,t)*w;
    }
    s:Surface; s.position=p; s.normal=normalize(m); u:=normalize(a);
    s.tangent=.{u.x,u.y,u.z,ifx (c.tangent>>30)!=0 then -1.0 else 1.0};
    s.uv=.{c.u,c.v}; s.color=.{byte_of(c.color,0)*b.red,byte_of(c.color,1)*b.green,byte_of(c.color,2)*b.blue,1};
    s.rough=1; s.metal=1; s.open=1; s.screen=to_screen(p); return s;
}
body_corner :: (vertex:int,thing:int)->Surface { return body_surface(vertex,thing); } @Vertices
// One's own hands are in front of every wall.
hand_corner :: (vertex:int,thing:int)->Surface { s:=body_surface(vertex,thing); s.screen.z=mix(s.screen.z,s.screen.w,0.55); return s; } @Vertices

car_glass :: (s:Surface)->Vector4 {
    t:=s; t.rough=0.05; t.metal=0; t.open=1; t.normal=normalize(s.normal); view:=normalize(frame.eye-s.position); if dot(t.normal,view)<0 t.normal=t.normal*-1.0;
    c:=lit(t,.{0.10,0.13,0.14,1}); c.w=0.38+0.5*pow(1-abs(dot(t.normal,view)),4); return c;
} @Shader
