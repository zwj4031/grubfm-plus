#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <string.h>
#include <sys/ioctl.h>
#include <linux/loop.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <errno.h>
int main(int argc,char**argv){
 if(argc!=4){fprintf(stderr,"usage: %s file offset sizelimit\n",argv[0]);return 2;}
 int ctl=open("/dev/loop-control",O_RDWR);
 if(ctl<0 && errno==ENOENT){
   /* No devtmpfs/mdev: create the node ourselves (10,237). */
   mknod("/dev/loop-control",S_IFCHR|0600,makedev(10,237));
   ctl=open("/dev/loop-control",O_RDWR);
 }
 if(ctl<0){perror("loop-control");return 1;}
 int n=ioctl(ctl,LOOP_CTL_GET_FREE);
 if(n<0){perror("GET_FREE");return 1;}
 char dev[64]; snprintf(dev,sizeof dev,"/dev/loop%d",n);
 int lfd=open(dev,O_RDWR);
 if(lfd<0 && errno==ENOENT){
   mknod(dev,S_IFCHR|0660,makedev(7,n));
   lfd=open(dev,O_RDWR);
 }
 if(lfd<0){perror(dev);return 1;}
 int ffd=open(argv[1],O_RDWR);
 if(ffd<0){perror(argv[1]);return 1;}
 if(ioctl(lfd,LOOP_SET_FD,ffd)<0){perror("SET_FD");return 1;}
 struct loop_info64 info; memset(&info,0,sizeof info);
 info.lo_offset=strtoull(argv[2],0,10);
 info.lo_sizelimit=strtoull(argv[3],0,10);
 if(ioctl(lfd,LOOP_SET_STATUS64,&info)<0){perror("SET_STATUS64");ioctl(lfd,LOOP_CLR_FD,0);return 1;}
 printf("%s\n",dev);
 return 0;
}
