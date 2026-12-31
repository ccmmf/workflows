a <- commandArgs(TRUE)
rd <- function(d) { fs <- sort(list.files(file.path(d,"IC_files"), "\\.nc$", recursive=TRUE, full.names=TRUE))
  setNames(lapply(fs, function(f){nc<-ncdf4::nc_open(f);on.exit(ncdf4::nc_close(nc));lapply(names(nc$var),function(n)ncdf4::ncvar_get(nc,n))}), sub(".*/IC_files/","",fs)) }
x <- rd(a[1]); y <- rd(a[2]); cat(a[3], ": files", length(y), " identical to head run:", identical(x, y), "\n"); quit(status = !identical(x,y))
