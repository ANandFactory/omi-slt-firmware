/*
 * Interactive shell commands for SD NAND.
 */
#include <stdlib.h>
#include <zephyr/device.h>
#include <zephyr/drivers/gpio.h>
#include <zephyr/fs/fs.h>
#include <zephyr/fs/littlefs.h>
#include <zephyr/kernel.h>
#include <zephyr/pm/device.h>
#include <zephyr/shell/shell.h>
#include <zephyr/storage/disk_access.h>

static const struct device *const sdcard =
    DEVICE_DT_GET(DT_NODELABEL(sdhc0));
static const struct gpio_dt_spec sd_en =
    GPIO_DT_SPEC_GET_OR(DT_NODELABEL(sdcard_en_pin), gpios, {0});

#define SD_DISK_NAME CONFIG_SDMMC_VOLUME_NAME

FS_LITTLEFS_DECLARE_DEFAULT_CONFIG(sd_lfs_cfg);

struct fs_mount_t sd_mp = {
    .type = FS_LITTLEFS,
    .fs_data = &sd_lfs_cfg,
    .storage_dev = (void *)SD_DISK_NAME,
    .mnt_point = "/sd",
    .flags = FS_MOUNT_FLAG_USE_DISK_ACCESS,
};

bool sd_mounted;

static int cmd_sd_mount(const struct shell *sh, size_t argc, char **argv)
{
    if (sd_mounted) {
        shell_print(sh, "Already mounted");
        return 0;
    }

    gpio_pin_configure_dt(&sd_en, GPIO_OUTPUT);
    gpio_pin_set_dt(&sd_en, 1);
    k_msleep(50);
    pm_device_action_run(sdcard, PM_DEVICE_ACTION_RESUME);

    uint32_t bc, bs;
    disk_access_init(SD_DISK_NAME);
    disk_access_ioctl(SD_DISK_NAME, DISK_IOCTL_GET_SECTOR_COUNT, &bc);
    disk_access_ioctl(SD_DISK_NAME, DISK_IOCTL_GET_SECTOR_SIZE, &bs);
    shell_print(sh, "SD: %u sectors x %u bytes = %u MB",
                bc, bs, (uint32_t)(((uint64_t)bc * bs) >> 20));
    disk_access_ioctl(SD_DISK_NAME, DISK_IOCTL_CTRL_DEINIT, NULL);

    int ret = fs_mount(&sd_mp);
    if (ret == -ENODEV) {
        shell_print(sh, "Formatting LittleFS...");
        ret = fs_mkfs(FS_LITTLEFS, (uintptr_t)sd_mp.storage_dev, NULL, 0);
        if (ret == 0) {
            ret = fs_mount(&sd_mp);
        }
    }

    if (ret == 0) {
        sd_mounted = true;
        shell_print(sh, "Mounted at /sd");
    } else {
        shell_error(sh, "Mount failed (%d)", ret);
    }
    return ret;
}

static int cmd_sd_unmount(const struct shell *sh, size_t argc, char **argv)
{
    if (!sd_mounted) {
        shell_print(sh, "Not mounted");
        return 0;
    }
    int ret = fs_unmount(&sd_mp);
    if (ret == 0) {
        sd_mounted = false;
        pm_device_action_run(sdcard, PM_DEVICE_ACTION_SUSPEND);
        shell_print(sh, "Unmounted");
    }
    return ret;
}

static int cmd_sd_ls(const struct shell *sh, size_t argc, char **argv)
{
    if (!sd_mounted) {
        shell_error(sh, "Not mounted");
        return -ENOEXEC;
    }
    const char *path = (argc >= 2) ? argv[1] : "/sd";
    struct fs_dir_t dir;
    struct fs_dirent ent;
    fs_dir_t_init(&dir);
    int ret = fs_opendir(&dir, path);
    if (ret) {
        shell_error(sh, "opendir %s failed (%d)", path, ret);
        return ret;
    }
    while (fs_readdir(&dir, &ent) == 0 && ent.name[0]) {
        shell_print(sh, "%c %8zu %s",
                    ent.type == FS_DIR_ENTRY_DIR ? 'd' : '-',
                    ent.size, ent.name);
    }
    fs_closedir(&dir);
    return 0;
}

static int cmd_sd_write(const struct shell *sh, size_t argc, char **argv)
{
    if (!sd_mounted) { shell_error(sh, "Not mounted"); return -ENOEXEC; }
    if (argc < 3) { shell_error(sh, "Usage: sd write <file> <data>"); return -EINVAL; }

    char path[128];
    snprintf(path, sizeof(path), "/sd/%s", argv[1]);
    struct fs_file_t f;
    fs_file_t_init(&f);
    int ret = fs_open(&f, path, FS_O_CREATE | FS_O_WRITE | FS_O_APPEND);
    if (ret) { shell_error(sh, "open failed (%d)", ret); return ret; }
    fs_write(&f, argv[2], strlen(argv[2]));
    fs_write(&f, "\n", 1);
    fs_close(&f);
    shell_print(sh, "Wrote to %s", path);
    return 0;
}

static int cmd_sd_read(const struct shell *sh, size_t argc, char **argv)
{
    if (!sd_mounted) { shell_error(sh, "Not mounted"); return -ENOEXEC; }
    if (argc < 2) { shell_error(sh, "Usage: sd read <file>"); return -EINVAL; }

    char path[128];
    snprintf(path, sizeof(path), "/sd/%s", argv[1]);
    struct fs_file_t f;
    fs_file_t_init(&f);
    int ret = fs_open(&f, path, FS_O_READ);
    if (ret) { shell_error(sh, "open failed (%d)", ret); return ret; }
    char buf[128];
    ssize_t n;
    while ((n = fs_read(&f, buf, sizeof(buf) - 1)) > 0) {
        buf[n] = '\0';
        shell_print(sh, "%s", buf);
    }
    fs_close(&f);
    return 0;
}

SHELL_STATIC_SUBCMD_SET_CREATE(sub_sd,
    SHELL_CMD(mount, NULL, "Mount SD", cmd_sd_mount),
    SHELL_CMD(unmount, NULL, "Unmount SD", cmd_sd_unmount),
    SHELL_CMD_ARG(ls, NULL, "List dir", cmd_sd_ls, 1, 1),
    SHELL_CMD_ARG(write, NULL, "Write file", cmd_sd_write, 3, 0),
    SHELL_CMD_ARG(read, NULL, "Read file", cmd_sd_read, 2, 0),
    SHELL_SUBCMD_SET_END);

SHELL_CMD_REGISTER(sd, &sub_sd, "SD card commands", NULL);
