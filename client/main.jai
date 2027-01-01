//
// The player's computer. Each tick: the keys, prediction. Each picture: the view, and what is in it.
//

client_load :: () {
    shaders_open(); shader_car_glass=find_shader("car_glass"); display_open(); effects_open(); sounds_open();
    if !land_open() || !field_open() || !chassis_open() || !people_open() || !scenery_open() || !bodies_open() return;
}
client_frame :: () {
    if !scenery_ready || !bodies_ready || !news_known return;
    controls_frame(); view_advance(); camera_place();
    scenery_draw();
    bodies_begin(); people_draw(); cars_draw(); loot_all_draw(); frags_draw(); arrows_draw(); supply_draw(); pieces_draw(); bodies_send();
    water_draw(); effects_draw(); sounds_step();
}
client_draw :: () {
    if !scenery_ready || !bodies_ready || !news_known return;
    pages_draw();
}
