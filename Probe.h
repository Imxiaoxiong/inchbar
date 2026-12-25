#include <sqlite3.h>
#include <stdint.h>
typedef struct { int64_t bytes, errors; int temp, wear, spare, warning; } Health;
typedef struct { int pid,parent; int64_t started,bytes,cpu,ram; char path[4096]; } Row;
int health(Health *h);
int processes(Row *out,int capacity,int *denied);
int workingPath(int pid,char *dst,int length);
int64_t startTime(int pid);
typedef struct {
    int64_t busy,idle,memory,swap,received,sent;
} Machine;
Machine machineRead(void);
void *fc_png_open(const char *path,int width,int height);
int fc_png_rows(void *ctx,const unsigned char *rgba,int count);
int fc_png_finish(void *ctx);
