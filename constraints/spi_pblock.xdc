create_pblock pblock_spi
add_cells_to_pblock [get_pblocks pblock_spi] [get_cells -quiet handheld_top/spi]
resize_pblock [get_pblocks pblock_spi] -add {X0Y1}
