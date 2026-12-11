#include <stdio.h>
#include <stdint.h>
#include <unistd.h>
#include <errno.h>
#include <sys/socket.h>
#include <sys/time.h>

#define BTPROTO_RFCOMM 3

struct sockaddr_rc {
    sa_family_t rc_family;
    uint8_t rc_bdaddr[6];
    uint8_t rc_channel;
};

int main(void)
{
    struct sockaddr_rc addr = {
        .rc_family = AF_BLUETOOTH,
        .rc_bdaddr = {0x55, 0x44, 0x33, 0x22, 0x11, 0x00},
        .rc_channel = 5
    };

    struct timeval timeout = {10, 0};

    int fd = socket(AF_BLUETOOTH, SOCK_STREAM, BTPROTO_RFCOMM);

    if (fd < 0) {
        perror("socket");
        return 1;
    }

    if (setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO,
                   &timeout, sizeof(timeout)) < 0) {
        perror("setsockopt");
        close(fd);
        return 1;
    }

    puts("Connecting to Netatmo RFCOMM channel 5...");
    fflush(stdout);

    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        perror("connect");
        close(fd);
        return 1;
    }

    puts("PASS: RFCOMM connection established");
    puts("Waiting for camera-initiated handshake...");
    fflush(stdout);

    unsigned char buf[4096];
    ssize_t n = recv(fd, buf, sizeof(buf), 0);

    if (n > 0) {
        printf("Received %zd bytes\n", n);
        if (n <= 16) {
            printf("HEX: ");
            for (ssize_t i = 0; i < n; i++)
                printf("%02x ", buf[i]);

            printf("\nASCII: ");
            for (ssize_t i = 0; i < n; i++)
                putchar(buf[i] >= 32 && buf[i] <= 126
                        ? buf[i] : '.');

            putchar('\n');
        } else {
            puts("Long response withheld");
        }

    } else if (n == 0) {
        puts("Camera closed connection");
    } else if (errno == EAGAIN || errno == EWOULDBLOCK) {
        puts("No unsolicited handshake received");
    } else {
        perror("recv");
    }

    close(fd);
    return 0;
}
