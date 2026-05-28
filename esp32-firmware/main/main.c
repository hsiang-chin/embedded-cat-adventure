/*
 * ESP32 Controller Client
 *
 * Boot sequence:
 *   1. If NVS has saved WiFi + server config → try STA connection (15 s timeout)
 *      Success → WebSocket + control task (normal operation)
 *      Fail    → start AP + HTTP config server, show error in web UI
 *   2. No saved config → AP + HTTP config server immediately
 *
 * AP SSID  : "ESP32-Controller"  (open, no password)
 * Config UI: http://192.168.4.1/
 *
 * Hardware:
 *   Joystick VRx → GPIO 34   Joystick VRy → GPIO 35
 *   Button JUMP  → GPIO 19   Button CROUCH → GPIO 32
 *   MPU-6050 SDA → GPIO 21   MPU-6050 SCL  → GPIO 22
 */

#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "freertos/event_groups.h"
#include "esp_system.h"
#include "esp_wifi.h"
#include "esp_event.h"
#include "esp_log.h"
#include "esp_netif.h"
#include "esp_http_server.h"
#include "nvs_flash.h"
#include "nvs.h"
#include "driver/gpio.h"
#include "driver/i2c_master.h"
#include "esp_adc/adc_oneshot.h"
#include "esp_websocket_client.h"
#include "cJSON.h"
#include "setup_page.h"

/* ── Hardware pins ──────────────────────────── */
#define JOYSTICK_X_CH     ADC_CHANNEL_6   /* GPIO 34 */
#define JOYSTICK_Y_CH     ADC_CHANNEL_7   /* GPIO 35 */
#define BTN_JUMP_GPIO     19
#define BTN_CROUCH_GPIO   32
#define I2C_SDA_GPIO      21
#define I2C_SCL_GPIO      22
#define I2C_FREQ_HZ       400000
#define MPU6050_ADDR      0x68
#define MPU6050_REG_PWR   0x6B
#define MPU6050_REG_ACCEL 0x3B
#define SEND_INTERVAL_MS  50
#define WS_PORT           8080

/* ── AP / STA config ────────────────────────── */
#define AP_SSID           "ESP32-Controller"
#define AP_MAX_CONN       4
#define STA_TIMEOUT_MS    15000
#define STA_MAX_RETRY     3

/* ── NVS keys ───────────────────────────────── */
#define NVS_NS            "wifi_cfg"
#define NVS_KEY_SSID      "ssid"
#define NVS_KEY_PASS      "pass"
#define NVS_KEY_SIP       "server_ip"

static const char *TAG = "esp32s";

/* ── Saved config ───────────────────────────── */
typedef struct {
    char ssid[64];
    char pass[64];
    char server_ip[32];
} app_cfg_t;

static app_cfg_t  s_cfg     = {0};
static bool       s_has_cfg = false;
static char       s_conn_err[160] = {0};   /* set on STA failure */
static bool       s_sta_ok  = false;       /* true once STA connected */

/* ── WiFi event group ───────────────────────── */
static EventGroupHandle_t s_wifi_eg;
#define EV_CONNECTED  BIT0
#define EV_FAILED     BIT1

static int  s_retry      = 0;
static bool s_connecting = false;

/* ── Peripheral handles ─────────────────────── */
static adc_oneshot_unit_handle_t     s_adc;
static i2c_master_bus_handle_t       s_i2c_bus;
static i2c_master_dev_handle_t       s_mpu;
static esp_websocket_client_handle_t s_ws  = NULL;
static httpd_handle_t                s_http = NULL;

/* ════════════════════════════════════════════
   NVS helpers
   ════════════════════════════════════════════ */
static bool nvs_load(app_cfg_t *c)
{
    nvs_handle_t h;
    if (nvs_open(NVS_NS, NVS_READONLY, &h) != ESP_OK) return false;
    size_t n;
    bool ok = true;
    n = sizeof(c->ssid);      ok &= (nvs_get_str(h, NVS_KEY_SSID, c->ssid,      &n) == ESP_OK);
    n = sizeof(c->pass);      ok &= (nvs_get_str(h, NVS_KEY_PASS, c->pass,      &n) == ESP_OK);
    n = sizeof(c->server_ip); ok &= (nvs_get_str(h, NVS_KEY_SIP,  c->server_ip, &n) == ESP_OK);
    nvs_close(h);
    return ok && c->ssid[0] != '\0';
}

static void nvs_save(const char *ssid, const char *pass, const char *sip)
{
    nvs_handle_t h;
    if (nvs_open(NVS_NS, NVS_READWRITE, &h) != ESP_OK) return;
    nvs_set_str(h, NVS_KEY_SSID, ssid);
    nvs_set_str(h, NVS_KEY_PASS, pass);
    nvs_set_str(h, NVS_KEY_SIP,  sip);
    nvs_commit(h);
    nvs_close(h);
    ESP_LOGI(TAG, "Config saved: ssid=%s sip=%s", ssid, sip);
}

/* ════════════════════════════════════════════
   URL-encoded form helpers
   ════════════════════════════════════════════ */
static void url_decode(char *dst, const char *src, size_t max)
{
    size_t i = 0;
    while (*src && i < max - 1) {
        if (*src == '+') {
            dst[i++] = ' '; src++;
        } else if (*src == '%' && src[1] && src[2]) {
            char hex[3] = {src[1], src[2], '\0'};
            dst[i++] = (char)strtol(hex, NULL, 16);
            src += 3;
        } else {
            dst[i++] = *src++;
        }
    }
    dst[i] = '\0';
}

static void form_field(const char *body, const char *key, char *dst, size_t max)
{
    char pat[80];
    snprintf(pat, sizeof(pat), "%s=", key);
    const char *p = strstr(body, pat);
    if (!p) { dst[0] = '\0'; return; }
    p += strlen(pat);
    const char *e = strchr(p, '&');
    size_t len = e ? (size_t)(e - p) : strlen(p);
    char tmp[256] = {0};
    if (len >= sizeof(tmp)) len = sizeof(tmp) - 1;
    memcpy(tmp, p, len);
    url_decode(dst, tmp, max);
}

/* ════════════════════════════════════════════
   WiFi
   ════════════════════════════════════════════ */
static void wifi_event_handler(void *arg, esp_event_base_t base,
                                int32_t id, void *data)
{
    if (base == WIFI_EVENT && id == WIFI_EVENT_STA_DISCONNECTED) {
        if (!s_connecting) return;
        wifi_event_sta_disconnected_t *ev = (wifi_event_sta_disconnected_t *)data;
        if (s_retry < STA_MAX_RETRY) {
            s_retry++;
            ESP_LOGI(TAG, "WiFi retry %d/%d (reason %d)", s_retry, STA_MAX_RETRY, ev->reason);
            esp_wifi_connect();
        } else {
            switch (ev->reason) {
                case WIFI_REASON_AUTH_FAIL:
                case WIFI_REASON_4WAY_HANDSHAKE_TIMEOUT:
                case WIFI_REASON_GROUP_KEY_UPDATE_TIMEOUT:
                    snprintf(s_conn_err, sizeof(s_conn_err),
                             "密碼錯誤，請重新輸入（錯誤碼 %d）", ev->reason);
                    break;
                case WIFI_REASON_NO_AP_FOUND:
                    snprintf(s_conn_err, sizeof(s_conn_err),
                             "找不到 WiFi「%s」，請確認 SSID 是否正確", s_cfg.ssid);
                    break;
                case WIFI_REASON_ASSOC_FAIL:
                case WIFI_REASON_HANDSHAKE_TIMEOUT:
                    snprintf(s_conn_err, sizeof(s_conn_err),
                             "連線被拒絕，請重試（錯誤碼 %d）", ev->reason);
                    break;
                default:
                    snprintf(s_conn_err, sizeof(s_conn_err),
                             "連線失敗（錯誤碼 %d）", ev->reason);
                    break;
            }
            xEventGroupSetBits(s_wifi_eg, EV_FAILED);
        }
    } else if (base == IP_EVENT && id == IP_EVENT_STA_GOT_IP) {
        ip_event_got_ip_t *ev = (ip_event_got_ip_t *)data;
        ESP_LOGI(TAG, "Got IP: " IPSTR, IP2STR(&ev->ip_info.ip));
        xEventGroupSetBits(s_wifi_eg, EV_CONNECTED);
    }
}

static void wifi_init(void)
{
    s_wifi_eg = xEventGroupCreate();
    ESP_ERROR_CHECK(esp_netif_init());
    ESP_ERROR_CHECK(esp_event_loop_create_default());
    esp_netif_create_default_wifi_ap();
    esp_netif_create_default_wifi_sta();

    wifi_init_config_t cfg = WIFI_INIT_CONFIG_DEFAULT();
    ESP_ERROR_CHECK(esp_wifi_init(&cfg));
    ESP_ERROR_CHECK(esp_wifi_set_mode(WIFI_MODE_APSTA));
    ESP_ERROR_CHECK(esp_event_handler_register(WIFI_EVENT, ESP_EVENT_ANY_ID,
                                               wifi_event_handler, NULL));
    ESP_ERROR_CHECK(esp_event_handler_register(IP_EVENT, IP_EVENT_STA_GOT_IP,
                                               wifi_event_handler, NULL));
}

static void ap_start(void)
{
    wifi_config_t ap_cfg = {
        .ap = {
            .ssid           = AP_SSID,
            .ssid_len       = strlen(AP_SSID),
            .channel        = 6,
            .authmode       = WIFI_AUTH_OPEN,
            .max_connection = AP_MAX_CONN,
        },
    };
    ESP_ERROR_CHECK(esp_wifi_set_config(WIFI_IF_AP, &ap_cfg));
    ESP_ERROR_CHECK(esp_wifi_start());
    ESP_LOGI(TAG, "AP started: SSID=%s  URL=http://192.168.4.1/", AP_SSID);
}

/* Returns true if STA connects within STA_TIMEOUT_MS */
static bool sta_connect(const app_cfg_t *c)
{
    xEventGroupClearBits(s_wifi_eg, EV_CONNECTED | EV_FAILED);
    s_retry = 0;

    wifi_config_t sta_cfg = {0};
    strlcpy((char *)sta_cfg.sta.ssid,     c->ssid, sizeof(sta_cfg.sta.ssid));
    strlcpy((char *)sta_cfg.sta.password, c->pass, sizeof(sta_cfg.sta.password));
    ESP_ERROR_CHECK(esp_wifi_set_config(WIFI_IF_STA, &sta_cfg));

    s_connecting = true;
    esp_wifi_connect();

    EventBits_t bits = xEventGroupWaitBits(s_wifi_eg, EV_CONNECTED | EV_FAILED,
                                            pdFALSE, pdFALSE,
                                            pdMS_TO_TICKS(STA_TIMEOUT_MS));
    s_connecting = false;

    if (bits & EV_CONNECTED) return true;
    if (!(bits & EV_FAILED)) {
        snprintf(s_conn_err, sizeof(s_conn_err),
                 "連線逾時，請確認路由器已開機且密碼正確");
    }
    return false;
}

/* ════════════════════════════════════════════
   HTTP handlers
   ════════════════════════════════════════════ */

/* GET / → HTML setup page */
static esp_err_t handle_root(httpd_req_t *req)
{
    httpd_resp_set_type(req, "text/html; charset=utf-8");
    httpd_resp_sendstr(req, SETUP_PAGE_HTML);
    return ESP_OK;
}

/* GET /config → JSON {ssid, sip, connected, error} */
static esp_err_t handle_config(httpd_req_t *req)
{
    cJSON *root = cJSON_CreateObject();
    cJSON_AddStringToObject(root, "ssid",      s_cfg.ssid);
    cJSON_AddStringToObject(root, "sip",       s_cfg.server_ip);
    cJSON_AddBoolToObject  (root, "connected", s_sta_ok);
    cJSON_AddStringToObject(root, "error",     s_conn_err);
    char *json = cJSON_PrintUnformatted(root);
    cJSON_Delete(root);
    httpd_resp_set_type(req, "application/json");
    httpd_resp_sendstr(req, json ? json : "{}");
    free(json);
    return ESP_OK;
}

/* GET /scan → JSON [{ssid, rssi, auth}...] */
static esp_err_t handle_scan(httpd_req_t *req)
{
    /* Run a blocking WiFi scan (a few seconds) */
    wifi_scan_config_t scan_cfg = {
        .show_hidden = false,
        .scan_type   = WIFI_SCAN_TYPE_ACTIVE,
    };
    esp_wifi_scan_start(&scan_cfg, true);  /* blocking */

    uint16_t count = 20;
    wifi_ap_record_t records[20];
    memset(records, 0, sizeof(records));
    esp_wifi_scan_get_ap_records(&count, records);

    cJSON *arr = cJSON_CreateArray();
    for (int i = 0; i < count; i++) {
        if (records[i].ssid[0] == '\0') continue;  /* skip hidden */
        cJSON *item = cJSON_CreateObject();
        cJSON_AddStringToObject(item, "ssid", (char *)records[i].ssid);
        cJSON_AddNumberToObject(item, "rssi", records[i].rssi);
        cJSON_AddBoolToObject  (item, "auth", records[i].authmode != WIFI_AUTH_OPEN);
        cJSON_AddItemToArray(arr, item);
    }
    char *json = cJSON_PrintUnformatted(arr);
    cJSON_Delete(arr);
    httpd_resp_set_type(req, "application/json");
    httpd_resp_sendstr(req, json ? json : "[]");
    free(json);
    return ESP_OK;
}

/* Delayed restart task (allows HTTP response to complete) */
static void restart_task(void *arg)
{
    vTaskDelay(pdMS_TO_TICKS(2000));
    esp_restart();
}

/* POST /save  body: ssid=...&pass=...&sip=... */
static esp_err_t handle_save(httpd_req_t *req)
{
    char body[512] = {0};
    int  len = httpd_req_recv(req, body, sizeof(body) - 1);
    if (len <= 0) {
        httpd_resp_send_500(req);
        return ESP_FAIL;
    }
    body[len] = '\0';

    char ssid[64], pass[64], sip[32];
    form_field(body, "ssid", ssid, sizeof(ssid));
    form_field(body, "pass", pass, sizeof(pass));
    form_field(body, "sip",  sip,  sizeof(sip));

    if (ssid[0] == '\0' || sip[0] == '\0') {
        httpd_resp_set_status(req, "400 Bad Request");
        httpd_resp_set_type(req, "application/json");
        httpd_resp_sendstr(req, "{\"ok\":false,\"error\":\"missing fields\"}");
        return ESP_OK;
    }

    nvs_save(ssid, pass, sip);
    s_conn_err[0] = '\0';  /* clear previous error */

    httpd_resp_set_type(req, "application/json");
    httpd_resp_sendstr(req, "{\"ok\":true}");

    /* Restart after response is sent */
    xTaskCreate(restart_task, "restart", 1024, NULL, 3, NULL);
    return ESP_OK;
}

static void start_http_server(void)
{
    if (s_http) return;
    httpd_config_t cfg = HTTPD_DEFAULT_CONFIG();
    cfg.stack_size       = 8192;
    cfg.lru_purge_enable = true;
    if (httpd_start(&s_http, &cfg) != ESP_OK) {
        ESP_LOGE(TAG, "Failed to start HTTP server");
        return;
    }
    httpd_uri_t uris[] = {
        { .uri = "/",       .method = HTTP_GET,  .handler = handle_root   },
        { .uri = "/config", .method = HTTP_GET,  .handler = handle_config },
        { .uri = "/scan",   .method = HTTP_GET,  .handler = handle_scan   },
        { .uri = "/save",   .method = HTTP_POST, .handler = handle_save   },
    };
    for (int i = 0; i < 4; i++) httpd_register_uri_handler(s_http, &uris[i]);
    ESP_LOGI(TAG, "HTTP server started");
}

/* ════════════════════════════════════════════
   ADC (joystick)
   ════════════════════════════════════════════ */
static void adc_init(void)
{
    adc_oneshot_unit_init_cfg_t unit_cfg = { .unit_id = ADC_UNIT_1 };
    ESP_ERROR_CHECK(adc_oneshot_new_unit(&unit_cfg, &s_adc));
    adc_oneshot_chan_cfg_t chan_cfg = {
        .atten    = ADC_ATTEN_DB_12,
        .bitwidth = ADC_BITWIDTH_DEFAULT,
    };
    ESP_ERROR_CHECK(adc_oneshot_config_channel(s_adc, JOYSTICK_X_CH, &chan_cfg));
    ESP_ERROR_CHECK(adc_oneshot_config_channel(s_adc, JOYSTICK_Y_CH, &chan_cfg));
}

/* Maps raw 12-bit ADC (0–4095, centre ~2048) to -255..255 */
static int adc_to_axis(int raw)
{
    int c = raw - 2048;
    return (c * 255) / 2048;
}

/* ════════════════════════════════════════════
   GPIO (buttons)
   ════════════════════════════════════════════ */
static void gpio_init_buttons(void)
{
    gpio_config_t cfg = {
        .pin_bit_mask = (1ULL << BTN_JUMP_GPIO) | (1ULL << BTN_CROUCH_GPIO),
        .mode         = GPIO_MODE_INPUT,
        .pull_up_en   = GPIO_PULLUP_ENABLE,
        .pull_down_en = GPIO_PULLDOWN_DISABLE,
        .intr_type    = GPIO_INTR_DISABLE,
    };
    gpio_config(&cfg);
}

/* ════════════════════════════════════════════
   I2C + MPU-6050
   ════════════════════════════════════════════ */
static void i2c_init(void)
{
    i2c_master_bus_config_t bus_cfg = {
        .clk_source                   = I2C_CLK_SRC_DEFAULT,
        .i2c_port                     = I2C_NUM_0,
        .sda_io_num                   = I2C_SDA_GPIO,
        .scl_io_num                   = I2C_SCL_GPIO,
        .glitch_ignore_cnt            = 7,
        .flags.enable_internal_pullup = true,
    };
    ESP_ERROR_CHECK(i2c_new_master_bus(&bus_cfg, &s_i2c_bus));

    i2c_device_config_t dev_cfg = {
        .dev_addr_length = I2C_ADDR_BIT_LEN_7,
        .device_address  = MPU6050_ADDR,
        .scl_speed_hz    = I2C_FREQ_HZ,
    };
    ESP_ERROR_CHECK(i2c_master_bus_add_device(s_i2c_bus, &dev_cfg, &s_mpu));
}

static esp_err_t mpu_write_reg(uint8_t reg, uint8_t val)
{
    uint8_t buf[2] = {reg, val};
    return i2c_master_transmit(s_mpu, buf, 2, pdMS_TO_TICKS(100));
}

static void mpu_read_accel(float *ax, float *ay, float *az)
{
    uint8_t reg = MPU6050_REG_ACCEL, buf[6];
    i2c_master_transmit_receive(s_mpu, &reg, 1, buf, 6, pdMS_TO_TICKS(100));
    *ax = (int16_t)((buf[0] << 8) | buf[1]) / 16384.0f;
    *ay = (int16_t)((buf[2] << 8) | buf[3]) / 16384.0f;
    *az = (int16_t)((buf[4] << 8) | buf[5]) / 16384.0f;
}

static void mpu_init(void)
{
    esp_err_t err = mpu_write_reg(MPU6050_REG_PWR, 0x00);
    if (err != ESP_OK) ESP_LOGW(TAG, "MPU-6050 init failed: %s", esp_err_to_name(err));
    else               ESP_LOGI(TAG, "MPU-6050 ready");
}

/* ════════════════════════════════════════════
   WebSocket
   ════════════════════════════════════════════ */
static void ws_event_handler(void *arg, esp_event_base_t base,
                              int32_t id, void *data)
{
    if      (id == WEBSOCKET_EVENT_CONNECTED)    ESP_LOGI(TAG, "WebSocket connected");
    else if (id == WEBSOCKET_EVENT_DISCONNECTED) ESP_LOGI(TAG, "WebSocket disconnected");
    else if (id == WEBSOCKET_EVENT_ERROR)        ESP_LOGE(TAG, "WebSocket error");
}

static void ws_init(void)
{
    char uri[64];
    snprintf(uri, sizeof(uri), "ws://%s:%d", s_cfg.server_ip, WS_PORT);
    esp_websocket_client_config_t ws_cfg = {
        .uri                  = uri,
        .reconnect_timeout_ms = 3000,
        .network_timeout_ms   = 5000,
    };
    s_ws = esp_websocket_client_init(&ws_cfg);
    esp_websocket_register_events(s_ws, WEBSOCKET_EVENT_ANY, ws_event_handler, NULL);
    esp_websocket_client_start(s_ws);
    ESP_LOGI(TAG, "WebSocket connecting to %s", uri);
}

/* ════════════════════════════════════════════
   Control task (20 Hz sensor → WebSocket)
   ════════════════════════════════════════════ */
static void control_task(void *arg)
{
    for (;;) {
        int raw_x = 0, raw_y = 0;
        adc_oneshot_read(s_adc, JOYSTICK_X_CH, &raw_x);
        adc_oneshot_read(s_adc, JOYSTICK_Y_CH, &raw_y);
        int joy_x = -adc_to_axis(raw_x);
        int joy_y = -adc_to_axis(raw_y);

        bool btn_jump   = (gpio_get_level(BTN_JUMP_GPIO)   == 0);
        bool btn_crouch = (gpio_get_level(BTN_CROUCH_GPIO) == 0);

        float ax = 0, ay = 0, az = 0;
        mpu_read_accel(&ax, &ay, &az);

        cJSON *root = cJSON_CreateObject();
        cJSON_AddStringToObject(root, "device",        "esp32s");
        cJSON_AddNumberToObject(root, "joystick_x",    joy_x);
        cJSON_AddNumberToObject(root, "joystick_y",    joy_y);
        cJSON_AddBoolToObject  (root, "button_jump",   btn_jump);
        cJSON_AddBoolToObject  (root, "button_crouch", btn_crouch);
        cJSON_AddNumberToObject(root, "accel_x",       (double)ax);
        cJSON_AddNumberToObject(root, "accel_y",       (double)ay);
        cJSON_AddNumberToObject(root, "accel_z",       (double)az);
        char *msg = cJSON_PrintUnformatted(root);
        
        cJSON_Delete(root);

        if (msg) {
            ESP_LOGI(TAG, "Control data: %s", msg);
            if (esp_websocket_client_is_connected(s_ws)) {
                esp_websocket_client_send_text(s_ws, msg, strlen(msg),
                                               pdMS_TO_TICKS(500));
            }
            free(msg);
        }
        vTaskDelay(pdMS_TO_TICKS(SEND_INTERVAL_MS));
    }
}

/* ════════════════════════════════════════════
   Entry point
   ════════════════════════════════════════════ */
void app_main(void)
{
    ESP_ERROR_CHECK(nvs_flash_init());

    /* Peripherals (always needed, whether in AP or STA mode) */
    adc_init();
    gpio_init_buttons();
    i2c_init();
    mpu_init();

    /* WiFi init (APSTA mode) + always start AP */
    wifi_init();
    ap_start();   /* starts WiFi + AP; STA not yet configured */

    /* Load saved credentials */
    s_has_cfg = nvs_load(&s_cfg);

    if (s_has_cfg) {
        ESP_LOGI(TAG, "Saved config found, connecting to '%s'…", s_cfg.ssid);
        if (sta_connect(&s_cfg)) {
            /* ── Normal operation ── */
            s_sta_ok = true;
            s_conn_err[0] = '\0';
            ws_init();
            xTaskCreate(control_task, "ctrl", 4096, NULL, 5, NULL);
            /* Keep AP + HTTP server running so user can always reconfigure */
            start_http_server();
            ESP_LOGI(TAG, "Connected. Control task running.");
            return;  /* app_main task exits; ctrl task + HTTP server continue */
        }
        /* STA failed — s_conn_err is already set by the event handler */
        ESP_LOGW(TAG, "STA failed: %s", s_conn_err);
    } else {
        ESP_LOGI(TAG, "No saved config. Starting AP config mode.");
    }

    /* ── AP config mode (no credentials, or STA failed) ── */
    start_http_server();
    ESP_LOGI(TAG, "AP config mode active. Connect to '%s' and open http://192.168.4.1/",
             AP_SSID);

    /* Block forever — user submits form → POST /save → esp_restart() */
    while (1) {
        vTaskDelay(pdMS_TO_TICKS(5000));
    }
}
