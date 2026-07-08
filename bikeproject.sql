/*
bike stores relational
---------------------------------
مدیریت متوجه  چالش های اساسی در مجموعه هست :
۱.محاسبه تاخیر ارسال هر فروشگاه و رتبه بندی فروشگاه ها از نظر زمان ارسال 
*/
-------------------------------------
with order_delay as (
                      select o.order_id as [order_id]
                             ,o.store_id as [store_id]
                             ,st.store_name as [store_name]
                             ,DATEDIFF(DAY,o.required_date,o.shipped_date) as [delay_days]
                      from dbo.orders as o left join dbo.stores as st on (o.store_id = st.store_id)
                      where o.shipped_date is not null /* سفارشاتی که هنوز ارسال نشدند از جدول حذف میشن */
                         ),
store_avg_delay as (
                     select store_id
                            ,store_name
                            ,COUNT(order_id) as [total_shipment]
                            ,ROUND(AVG(delay_days * 1.0),2) AS avg_delay_days
                            ,SUM(case when delay_days > 0 then 1 else 0 end) as [late_orders_count]
                            ,ROUND((SUM(case when delay_days > 0 then 1.0 else 0.0 end) / COUNT(order_id)) * 100, 2) as [delayed_percentage]
                     from order_delay
                     group by store_id,store_name
                      )
select store_id
      ,store_name
      ,total_shipment
      ,avg_delay_days
      ,late_orders_count
      ,delayed_percentage
      ,rank() over(order by avg_delay_days desc) as [delay_rank]
from store_avg_delay
order by delay_rank
--------------------------------------------------
/*
کدام کارمندان بیشترین سود خالص را تولید کردند 
*/
with staff_sales as (
                      select sta.staff_id as [staff_id]
                             ,sta.first_name + ' '+ sta.last_name as [fullname]
                             ,oi.order_id 
                             ,oi.product_id 
                             ,oi.quantity 
                             ,oi.list_price 
                             ,oi.discount
                             ,(oi.list_price * oi.quantity) as [gross_revenu]
                             ,(oi.list_price * oi.quantity * oi.discount) as [discount_amount] 
                             ,(oi.list_price * oi.quantity * (1-oi.discount)) as [net_revenue]       
                      from dbo.orders as o
                      join dbo.staffs as sta on (o.staff_id = sta.staff_id)
                      join dbo.order_items as oi on (o.order_id = oi.order_id)
                        ),
sales_summary as (
                   select staff_id
                          ,fullname
                          ,sum(gross_revenu) as [total_gross_revenue]
                          ,sum(discount_amount) as [total_discount_given]
                          ,sum(net_revenue) as [total_net_profit]
                   from staff_sales
                   group by staff_id,fullname
                    )
select staff_id
       ,fullname
       ,total_gross_revenue
       ,total_discount_given
       ,total_net_profit
       ,RANK() over(order by total_net_profit desc) as [profit_rank]
from sales_summary
order by profit_rank

 ------------------------------------------------------------
 /*
 پرفروش ترین دسته بندی ها  در هر شعبه
 */
with sold_qty as (
                   select o.store_id
                          ,oi.product_id
                          ,sum(oi.quantity) as [total_sold]
                   from dbo.orders as o 
                   join dbo.order_items as oi on (o.order_id = oi.order_id)
                   group by o.store_id,oi.product_id
                      ),
category_sales as (
                    select sq.store_id
                           ,c.category_name as [category_name]
                           ,sum(sq.total_sold) as [category_total_sold]
                    from sold_qty as sq
                    join products as p on (sq.product_id = p.product_id)
                    join categories as c on (p.category_id = c.category_id)
                    group by sq.store_id,c.category_name
                       )
select cs.store_id
       ,s.store_name
       ,cs.category_name
       ,cs.category_total_sold
       ,RANK() over(partition by cs.store_id order by cs.category_total_sold desc) as [category_rank_in_store]
from category_sales as cs 
join dbo.stores as s on (cs.store_id = s.store_id)

---------------------
/*
کالاهای رسوب کرده در فروشگاه که به فروش نرفته اند
*/
with sold_qty as (
                   select o.store_id
                          ,oi.product_id
                          ,sum(oi.quantity) as [total_sold]
                   from dbo.orders as o 
                   join dbo.order_items as oi on (o.order_id = oi.order_id)
                   group by o.store_id,oi.product_id
                      )
select s.store_id
       ,store_name
       ,p.product_id
       ,p.product_name
       ,st.quantity as [stock_quantity]
from dbo.stocks as st 
join products as p on (st.product_id = p.product_id)
join dbo.stores as s on (st.store_id = s.store_id)
where st.quantity > 20 
      and not exists (
                        select 1
                        from sold_qty as sq
                        where sq.store_id = st.store_id
                              and sq.product_id = st.product_id
                        )
order by st.quantity desc

-------------------------------------------------------------------------
/*
بخش بندی مشتریان به روش 
rfm
*/
with rfm_base as (
                    select o.customer_id
                           ,DATEDIFF(DAY,
                                     MAX(o.order_date),
                                     (select dateadd(day,1,max(order_date)) from dbo.orders)) as [recency]   
                           ,COUNT(distinct(o.order_id)) as [fequency]
                           ,sum(oi.quantity * oi.list_price * (1 - oi.discount)) as [monetary]
                    from dbo.orders as o
                    join dbo.order_items as oi on (o.order_id = oi.order_id)
                    group by customer_id
                     ),
segment as (
             select rb.customer_id
                    ,cu.first_name + ' ' + cu.last_name as [fullname]
                    ,rb.recency
                    ,rb.fequency
                    ,rb.monetary
                    ,case when rb.recency <= 150 and rb.fequency >= 3 and rb.monetary >= 4000 then 'VIP'
                          when rb.recency <= 300 and rb.fequency >= 2  then 'loyal customers'
                          when rb.recency <= 90 and rb.fequency <= 2 then 'new customers'
                          when rb.recency >= 500 then 'at risk'
                          when rb.recency >= 1000 then 'lost'
                          else 'potential' 
                     end as [customer_segment]
             from rfm_base as rb 
             join dbo.customers as cu on (rb.customer_id = cu.customer_id)
               )

select customer_segment
       ,count(*) as [total_customers]
from segment
group by customer_segment       





