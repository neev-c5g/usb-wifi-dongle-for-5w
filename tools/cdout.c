/* bin/cdout MAJOR MINOR: tells a USB Wi-Fi dongle that shows itself as a CD drive (its Windows driver disc)
 * to eject the disc; it comes back as the Wi-Fi device. SCSI START STOP UNIT, load/eject, stop. GPL-2.0, neev-c5g. */
#include <fcntl.h>
#include <scsi/sg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>
int main(int n, char **v) {
    char node[64];
    unsigned char cdb[6] = {0x1b, 0, 0, 0, 2, 0}, sense[32];
    struct sg_io_hdr io;
    int fd, r;
    if (n != 3) return 2;
    snprintf(node, sizeof node, "/dev/.cdout.%d", (int)getpid());
    if (mknod(node, S_IFCHR | 0600, (dev_t)((atoi(v[1]) << 8) | atoi(v[2])))) { perror("mknod"); return 1; }
    fd = open(node, O_RDWR | O_NONBLOCK);
    unlink(node);
    if (fd < 0) { perror("open"); return 1; }
    memset(&io, 0, sizeof io);
    io.interface_id = 'S'; io.dxfer_direction = SG_DXFER_NONE; io.cmd_len = sizeof cdb; io.cmdp = cdb;
    io.mx_sb_len = sizeof sense; io.sbp = sense; io.timeout = 5000;
    r = ioctl(fd, SG_IO, &io);
    if (r) perror("SG_IO"); else printf("status %d host %d\n", io.status, io.host_status);
    close(fd);
    return r ? 1 : 0;
}
