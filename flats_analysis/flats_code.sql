/* Aнализ данных для агентства недвижимости
 * ad hoc задачи
*/ 


-- Задача 1: Время активности объявлений
-- Определим аномальные значения (выбросы) по значению перцентилей:
WITH limits AS (
    SELECT
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY total_area) AS total_area_limit,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY rooms) AS rooms_limit,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY balcony) AS balcony_limit,
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_h,
        PERCENTILE_CONT(0.01) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_l
    FROM real_estate.flats
),
-- Найдём id объявлений, которые не содержат выбросы, также оставим пропущенные данные:
filtered_id AS (
    SELECT id
    FROM real_estate.flats
    WHERE
        total_area < (SELECT total_area_limit FROM limits)
        AND (rooms < (SELECT rooms_limit FROM limits) OR rooms IS NULL)
        AND (balcony < (SELECT balcony_limit FROM limits) OR balcony IS NULL)
        AND ((ceiling_height < (SELECT ceiling_height_limit_h FROM limits)
            AND ceiling_height > (SELECT ceiling_height_limit_l FROM limits)) OR ceiling_height IS NULL)
    ),
-- Выделяем категории по активности объявления за 2015-2018 год, выделяем города ленобласти и Санкт-Петербург.
-- Выводим нужные поля и считаем цену за кв метр.
flats_data AS (SELECT CASE 
		      	WHEN f.city_id = '6X8I' THEN 'Санкт-Петербург'
		      	-- city_id я вычислила заранее на этапе исследования данных, так что таблицу с городами не присоединяла
		      	ELSE 'Ленинградская область'
		      END AS region,
		      CASE
			    WHEN days_exposition BETWEEN 1 AND 30 THEN '1-30 days'
			    WHEN days_exposition BETWEEN 31 AND 90 THEN '31-90 days'
			    WHEN days_exposition BETWEEN 91 AND 180 THEN '91-180 days'
			    WHEN days_exposition > 180 THEN '181+ days'
			    ELSE 'non category'
		      END AS time_category,
		      a.id,
		      a.last_price,
		      a.last_price/f.total_area AS price_per_1m,
		      f.total_area,
		      f.rooms,
		      f.balcony,
		      f.floors_total,
		      f.floor
		FROM real_estate.advertisement a 
		JOIN filtered_id AS fi USING(id)
		JOIN real_estate.flats f USING(id)
		WHERE (first_day_exposition BETWEEN '2015-01-01' AND '2018-12-31') AND type_id = 'F8EM'),
-- Вычисляем количество продаваемых квартир по категориям и параметры: ср. стоимость кв. метра, ср. площадь недвижимости, количество комнат, балконов, этажей
-- Основные тенденции в ленобласти и СП совпадают, активные объявления выше по цене и больше по площади. В Петербурге выше этажность домов и цены.
flats_stat AS (SELECT region,
		       time_category,
		       COUNT(id) AS count_flats,
		       ROUND(AVG(total_area)::NUMERIC,1) AS avg_area,
		       ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY total_area)::numeric,2) AS area_median,
		       ROUND(AVG(price_per_1m)::NUMERIC) AS avg_price_per_1m,
		       ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY price_per_1m)::numeric) AS price_median,
		       ROUND(AVG(rooms::numeric),1) AS avg_rooms,
		       PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY rooms) AS rooms_median,
		       ROUND(AVG(balcony::numeric),1) AS avg_balcony,
		       PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY balcony) AS balcony_median,
		       PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY floor) AS floor_median,
		       PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY floors_total) AS floors_total_median
		FROM flats_data
		GROUP BY region, time_category
		ORDER BY region, count_flats DESC)
-- Считаем долю от количества квартир для каждой категории. Считаю отдельным подзапросом, тк оконные не работают при группировке
SELECT region,
       time_category,
       count_flats,
       ROUND(count_flats::numeric/SUM(count_flats) OVER(PARTITION BY region),2) AS flats_share,
       avg_area,
       area_median,
       avg_price_per_1m,
       avg_rooms,
       rooms_median,
       balcony_median,
       floor_median,
       floors_total_median
FROM flats_stat;

-- Задача 2: Сезонность объявлений
-- Определим аномальные значения (выбросы) по значению перцентилей:
WITH limits AS (
    SELECT
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY total_area) AS total_area_limit,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY rooms) AS rooms_limit,
        PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY balcony) AS balcony_limit,
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_h,
        PERCENTILE_CONT(0.01) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_l
    FROM real_estate.flats
),
-- Найдём id объявлений, которые не содержат выбросы, также оставим пропущенные данные:
filtered_id AS(
    SELECT id
    FROM real_estate.flats
    WHERE
        total_area < (SELECT total_area_limit FROM limits)
        AND (rooms < (SELECT rooms_limit FROM limits) OR rooms IS NULL)
        AND (balcony < (SELECT balcony_limit FROM limits) OR balcony IS NULL)
        AND ((ceiling_height < (SELECT ceiling_height_limit_h FROM limits)
            AND ceiling_height > (SELECT ceiling_height_limit_l FROM limits)) OR ceiling_height IS NULL)
    ),

-- Выбираем городские объявления и выводим нужные данные. 
period_data AS (SELECT a.id,
	       a.first_day_exposition,
	       a.first_day_exposition + a.days_exposition::integer AS last_day_exposition,
	       EXTRACT(MONTH FROM a.first_day_exposition) AS start_month,
	       -- решила дополнительно посчитать примерно сколько месяцев висело объявление
	       EXTRACT(YEAR FROM AGE((a.first_day_exposition + a.days_exposition::integer),a.first_day_exposition))*12 + EXTRACT(MONTH FROM AGE((a.first_day_exposition + a.days_exposition::integer),a.first_day_exposition)) AS month_activity,
	       -- складываю столбец типа data с целым числом тк система воспринимает это как день
	       EXTRACT(MONTH FROM (a.first_day_exposition + a.days_exposition::integer)) AS finish_month,
	       a.last_price/f.total_area AS price_per_1m,
	       f.total_area
	FROM real_estate.advertisement a
	JOIN filtered_id AS fi USING(id)
	JOIN real_estate.flats f USING(id)
	WHERE f.type_id = 'F8EM' AND EXTRACT(YEAR FROM a.first_day_exposition) BETWEEN 2015 AND 2018),
-- Группируем по дате публикации, считаем статистику
start_period AS (SELECT start_month,
                COUNT(id) AS s_count_flats,
                ROUND(AVG(price_per_1m)::NUMERIC) AS s_price_per_1m,
                ROUND(AVG(total_area)::NUMERIC,2) AS s_avg_area
     FROM period_data
     GROUP BY start_month
     ORDER BY start_month),
-- Группируем по дате снятия объявления, считаем статистику
finish_period AS (SELECT finish_month,
                COUNT(id) AS f_count_flats,
                ROUND(AVG(price_per_1m)::NUMERIC) AS f_price_per_1m,
                ROUND(AVG(total_area)::NUMERIC,2) AS f_avg_area,
                ROUND(AVG(month_activity)) AS avg_month_activity
     FROM period_data
     GROUP BY finish_month
     ORDER BY finish_month)
-- Итоговый запрос, сравниваем статистику по месяцам. 
-- Добавляем долю каждого месяца в разрезе объявлений и площадь в момент публикации
SELECT start_month AS month,
       s_count_flats,
       ROUND(s_count_flats::numeric/SUM(s_count_flats) OVER(),2) AS s_share,
       f_count_flats,
       ROUND(f_count_flats::numeric/SUM(f_count_flats) OVER(),2) AS f_share,
       f_price_per_1m,
       s_avg_area,
       f_avg_area,
       avg_month_activity AS month_act
FROM start_period sp
-- джойн чтобы исключить null в finish month
JOIN finish_period fp ON sp.start_month = fp.finish_month
ORDER BY month;
