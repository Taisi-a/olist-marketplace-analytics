# Источник данных

В проекте используется открытый набор данных Brazilian E-Commerce Public Dataset by Olist.

[Скачать датасет на Kaggle](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce)

## Подготовка данных

Необходимо скачать архив и разместить следующие CSV-файлы в директории `data/raw/`:

- olist_customers_dataset.csv
- olist_geolocation_dataset.csv
- olist_order_items_dataset.csv
- olist_order_payments_dataset.csv
- olist_order_reviews_dataset.csv
- olist_orders_dataset.csv
- olist_products_dataset.csv
- olist_sellers_dataset.csv
- product_category_name_translation.csv

## Структура директории

- `raw/` — исходные данные.
- `processed/` — обработанные данные.
- `processed/dashboard/` — аналитические датасеты для импорта в DataLens.

Исходные и обработанные датасеты не включены в репозиторий. Для воспроизведения исследования необходимо самостоятельно скачать исходные данные, выполнить SQL-скрипты и запустить скрипт экспорта.