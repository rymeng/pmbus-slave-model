#include "board_print.h"

static int board_open_onboard_sci(const char *path, unsigned int flags, int llv_fd);
static int board_close_onboard_sci(int dev_fd);
static int board_read_onboard_sci(int dev_fd, char *buf, unsigned int count);
static int board_write_onboard_sci(int dev_fd, const char *buf, unsigned int count);
static off_t board_lseek_onboard_sci(int dev_fd, off_t offset, int origin);
static int board_unlink_onboard_sci(const char *path);
static int board_rename_onboard_sci(const char *old_name, const char *new_name);

FILE *stdout_handle = NULL;

void board_print_sci_init(void)
{
    add_device("onboard_sci",
        _SSA,
        board_open_onboard_sci,
        board_close_onboard_sci,
        board_read_onboard_sci,
        board_write_onboard_sci,
        board_lseek_onboard_sci,
        board_unlink_onboard_sci,
        board_rename_onboard_sci
    );
    stdout_handle = freopen("onboard_sci:", "w", stdout);
    setvbuf(stdout, NULL, _IONBF, 0);

    return;
}

static int board_open_onboard_sci(const char *path, unsigned int flags, int llv_fd)
{
    (void)path;
    (void)llv_fd;

    if ((flags & O_WRONLY) == O_WRONLY) {
        SysCtl_enablePeripheral(SYSCTL_PERIPH_CLK_SCIA);

        /* Configure GPIO29 as SCIA TX */
        GPIO_setPinConfig(GPIO_29_SCIA_TX);
        GPIO_setAnalogMode(29UL, GPIO_ANALOG_DISABLED);

        SCI_resetChannels(SCIA_BASE);
        SCI_performSoftwareReset(SCIA_BASE);
        SCI_setConfig(
            SCIA_BASE,
            lspclk_rate_hz,
            115200UL,
            SCI_CONFIG_WLEN_8 | SCI_CONFIG_PAR_NONE | SCI_CONFIG_STOP_ONE
        );
        SCI_enableTxModule(SCIA_BASE);

        return 1;
    }

    return -1;
}

static int board_close_onboard_sci(int dev_fd)
{
    (void)dev_fd;

    SysCtl_disablePeripheral(SYSCTL_PERIPH_CLK_SCIA);

    return 0;
}

static int board_read_onboard_sci(int dev_fd, char *buf, unsigned int count)
{
    (void)dev_fd;
    (void)buf;
    (void)count;

    return -1;
}

static int board_write_onboard_sci(int dev_fd, const char *buf, unsigned int count)
{
    (void)dev_fd;

    uint32_t i = 0UL;

    for (i = 0UL; i < count; ++i) {
        while ((HWREGH(SCIA_BASE + SCI_O_CTL2) & SCI_CTL2_TXRDY) != SCI_CTL2_TXRDY) {
            ;
        }
        HWREGH(SCIA_BASE + SCI_O_TXBUF) = (uint16_t)(*(buf + i));
    }

    return ((int)i <= INT_MAX) ? (int)i : INT_MAX;
}

static off_t board_lseek_onboard_sci(int dev_fd, off_t offset, int origin)
{
    (void)dev_fd;
    (void)offset;
    (void)origin;

    return (off_t)-1;
}

static int board_unlink_onboard_sci(const char *path)
{
    (void)path;

    return -1;
}

static int board_rename_onboard_sci(const char *old_name, const char *new_name)
{
    (void)old_name;
    (void)new_name;

    return -1;
}
