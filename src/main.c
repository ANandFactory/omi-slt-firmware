#include <zephyr/bluetooth/bluetooth.h>
#include <zephyr/bluetooth/conn.h>
#include <zephyr/drivers/gpio.h>
#include <zephyr/dt-bindings/gpio/nordic-nrf-gpio.h>
#include <zephyr/kernel.h>
#include <zephyr/shell/shell.h>

static const struct gpio_dt_spec rfsw_en =
    GPIO_DT_SPEC_GET_OR(DT_NODELABEL(rfsw_en_pin), gpios, {0});

static const struct bt_data slt_ad[] = {
    BT_DATA_BYTES(BT_DATA_FLAGS, (BT_LE_AD_GENERAL | BT_LE_AD_NO_BREDR)),
    BT_DATA(BT_DATA_NAME_COMPLETE, CONFIG_BT_DEVICE_NAME, sizeof(CONFIG_BT_DEVICE_NAME) - 1),
};

int main(void)
{
    gpio_pin_configure_dt(&rfsw_en, (GPIO_OUTPUT | NRF_GPIO_DRIVE_S0H1));
    gpio_pin_set_dt(&rfsw_en, 1);

    printk("\n=== Omi CV1 SLT Test Firmware ===\n");

    extern int slt_ble_ensure_service(void);

    int err = bt_enable(NULL);
    if (err) {
        printk("BLE init failed (%d)\n", err);
    } else {
        slt_ble_ensure_service();
        err = bt_le_adv_start(BT_LE_ADV_CONN, slt_ad, ARRAY_SIZE(slt_ad), NULL, 0);
        if (err) {
            printk("BLE adv failed (%d)\n", err);
        } else {
            printk("BLE advertising as '%s'\n", CONFIG_BT_DEVICE_NAME);
        }
    }

    printk("Type 'slt mic_to_sd <s>' or 'slt mic_to_ble <s>' or 'slt sd_to_ble'\n\n");

    while (1) {
        k_sleep(K_FOREVER);
    }

    return 0;
}
