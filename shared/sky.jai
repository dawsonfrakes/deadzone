// A late afternoon. The server tells it, so that everybody stands in the same light.
sky: Sky; @Networked
sky_open :: () {
    sky=.{};
    sky.sun=.{-0.52,0.62,0.42}; sky.light=.{1.0,0.90,0.74};
    sky.above=.{0.27,0.47,0.74}; sky.horizon=.{0.74,0.80,0.84}; sky.fog=0.00052;
}
