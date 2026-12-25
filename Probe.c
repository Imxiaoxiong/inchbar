#include "Probe.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/storage/nvme/NVMeSMARTLibExternal.h>
#include <libproc.h>
#include <string.h>
int health(Health *h) {
    io_service_t s=IOServiceGetMatchingService(0,IOServiceMatching("IOEmbeddedNVMeBlockDevice"));
    if(!s)return -1;
    IOCFPlugInInterface **plug=NULL;
    IONVMeSMARTInterface **a=NULL;
    SInt32 score;
    NVMeSMARTData d={};
    int e=IOCreatePlugInInterfaceForService(s,kIONVMeSMARTUserClientTypeID,kIOCFPlugInInterfaceID,&plug,&score);
    if(!e)e=(*plug)->QueryInterface(plug,CFUUIDGetUUIDBytes(kIONVMeSMARTInterfaceID),(void**)&a);
    if(!e)e=(*a)->SMARTReadData(a,&d);
    if(!e)*h=(Health){*d.DATA_UNITS_WRITTEN*512000LL,*d.MEDIA_ERRORS,d.TEMPERATURE-273,d.PERCENTAGE_USED,d.AVAILABLE_SPARE,d.CRITICAL_WARNING};
    if(a)(*a)->Release(a);
    if(plug)IODestroyPlugInInterface(plug);
    IOObjectRelease(s);
    return e;
}
static int64_t info(int pid,struct proc_bsdinfo *b){
    return proc_pidinfo(pid,PROC_PIDTBSDINFO,0,b,sizeof *b)==sizeof *b ?
        b->pbi_start_tvsec*1000000LL+b->pbi_start_tvusec:0;
}
int64_t startTime(int pid){struct proc_bsdinfo b;return info(pid,&b);}
int workingPath(int pid,char *dst,int length) {
    struct proc_vnodepathinfo path;
    if(proc_pidinfo(pid,PROC_PIDVNODEPATHINFO,0,&path,sizeof path)!=sizeof path)return 0;
    if(length <= 0)return 0;
    size_t n=strlcpy(dst,path.pvi_cdir.vip_path,length);
    return n < (size_t)length ? (int)n : 0;
}
int processes(Row *out,int capacity,int *denied){
    int ids[32768],n=proc_listallpids(ids,sizeof ids),k=0;
    *denied=0;
    for(int i=0;i<n && k<capacity;i++){
        struct proc_bsdinfo b;
        struct rusage_info_v2 r;
        int pid=ids[i];
        int64_t t=info(pid,&b);
        if(!t||proc_pid_rusage(pid,RUSAGE_INFO_V2,(void*)&r)){(*denied)++;continue;}
        Row *p=out+k++;
        p->pid=pid;p->parent=b.pbi_ppid;p->started=t;p->bytes=r.ri_diskio_byteswritten;
        p->cpu=r.ri_user_time+r.ri_system_time;p->ram=r.ri_phys_footprint;
        if(proc_pidpath(pid,p->path,sizeof p->path)<=0)strlcpy(p->path,b.pbi_name[0]?b.pbi_name:b.pbi_comm,sizeof p->path);
    }
    if(n>k+*denied)*denied=n-k;
    return k;
}

#include <mach/mach.h>
#include <sys/sysctl.h>
#include <net/if.h>
#include <net/route.h>
#include <stdlib.h>

Machine machineRead(void){
    Machine m={-1,-1,-1,-1,-1,-1};
    mach_port_t host=mach_host_self();
    host_cpu_load_info_data_t cpu;
    mach_msg_type_number_t len=HOST_CPU_LOAD_INFO_COUNT;
    if(host_statistics(host,HOST_CPU_LOAD_INFO,(host_info_t)&cpu,&len)==KERN_SUCCESS){
        m.busy=(int64_t)cpu.cpu_ticks[CPU_STATE_USER]+cpu.cpu_ticks[CPU_STATE_SYSTEM]+cpu.cpu_ticks[CPU_STATE_NICE];
        m.idle=cpu.cpu_ticks[CPU_STATE_IDLE];
    }
    vm_statistics64_data_t vm;
    len=HOST_VM_INFO64_COUNT;
    if(host_statistics64(host,HOST_VM_INFO64,(host_info64_t)&vm,&len)==KERN_SUCCESS){
        int64_t pages=(int64_t)vm.internal_page_count+vm.wire_count+vm.compressor_page_count-vm.purgeable_count;
        if(pages>0)m.memory=pages*vm_page_size;
    }
    mach_port_deallocate(mach_task_self(),host);
    struct xsw_usage swap;
    size_t n=sizeof swap;
    if(sysctlbyname("vm.swapusage",&swap,&n,NULL,0)==0)m.swap=swap.xsu_used;
    int mib[]={CTL_NET,PF_ROUTE,0,0,NET_RT_IFLIST2,0};
    n=0;
    if(sysctl(mib,6,NULL,&n,NULL,0)!=0 || n==0 || n>16777216)return m;
    char *buf=malloc(n);
    if(!buf)return m;
    if(sysctl(mib,6,buf,&n,NULL,0)==0){
        for(size_t i=0;i+sizeof(struct rt_msghdr)<=n;){
            struct if_msghdr2 hdr;
            if(i+sizeof hdr>n)break;
            memcpy(&hdr,buf+i,sizeof hdr);
            if(hdr.ifm_msglen==0 || i+hdr.ifm_msglen>n)break;
            i+=hdr.ifm_msglen;
            if(hdr.ifm_type!=RTM_IFINFO2 || hdr.ifm_msglen<sizeof hdr)continue;
            char name[IF_NAMESIZE];
            if(!if_indextoname(hdr.ifm_index,name) || strncmp(name,"en",2)!=0)continue;
            if(m.received<0){m.received=0;m.sent=0;}
            m.received+=hdr.ifm_data.ifi_ibytes;
            m.sent+=hdr.ifm_data.ifi_obytes;
        }
    }
    free(buf);
    return m;
}

// Encode bounded strips. No second full-height bitmap for stitched captures.
#include <zlib.h>
#include <stdio.h>
#include <arpa/inet.h>
typedef struct {FILE *file; z_stream z; int stride, left; unsigned char buffer[65536];} FCEncoder;
static int fc_chunk(FILE *f,const char *tag,const unsigned char *p,uint32_t n){
 uint32_t sz=htonl(n);
 uLong crc=crc32(0,(const Bytef*)tag,4);
 if(n)crc=crc32(crc,p,n);
 uint32_t checksum=htonl((uint32_t)crc);
 return fwrite(&sz,4,1,f)==1 && fwrite(tag,4,1,f)==1 && (!n||fwrite(p,1,n,f)==n) && fwrite(&checksum,4,1,f)==1;
}
void *fc_png_open(const char *path,int width,int height) {
 if(width<1||width>32768||height<1||height>300000)return NULL;
 FCEncoder *c=calloc(1,sizeof *c); if(!c)return NULL;
 c->file=fopen(path,"wbx"); c->stride=width*4;c->left=height;
 unsigned char hdr[13]={0,0,0,0,0,0,0,0,8,6,0,0,0};
 uint32_t w=htonl(width),h=htonl(height);memcpy(hdr,&w,4);memcpy(hdr+4,&h,4);
 if(!c->file||fwrite("\211PNG\r\n\032\n",1,8,c->file)!=8||!fc_chunk(c->file,"IHDR",hdr,13)||deflateInit(&c->z,2)!=Z_OK){
 if(c->file)fclose(c->file);free(c);return NULL;}
 return c;
}
static int fc_feed(FCEncoder *c,const unsigned char *p,int n,int final){
 c->z.next_in=(Bytef*)p;c->z.avail_in=n;
 do{
 c->z.next_out=c->buffer;c->z.avail_out=sizeof c->buffer;
 int rc=deflate(&c->z,final?Z_FINISH:Z_NO_FLUSH);
 if(rc!=Z_OK && rc!=Z_STREAM_END)return 0;
 unsigned used=sizeof(c->buffer)-c->z.avail_out;
 if(used&&!fc_chunk(c->file,"IDAT",c->buffer,used))return 0;
 if(rc==Z_STREAM_END)return 1;
 }while(final||c->z.avail_in);
 return 1;
}
int fc_png_rows(void *ctx,const unsigned char *p,int count){
 FCEncoder *c=ctx;unsigned char filter=0;
 if(count<0||count>c->left)return 0;
 for(int i=0;i<count;i++,p+=c->stride)
 if(!fc_feed(c,&filter,1,0)||!fc_feed(c,p,c->stride,0))return 0;
 c->left-=count;return 1;
}
int fc_png_finish(void *ctx){
 FCEncoder *c=ctx;
 int ok=c->left==0&&fc_feed(c,NULL,0,1)&&fc_chunk(c->file,"IEND",NULL,0);
 if(deflateEnd(&c->z)!=Z_OK)ok=0;
 if(fclose(c->file))ok=0;free(c);return ok;
}
