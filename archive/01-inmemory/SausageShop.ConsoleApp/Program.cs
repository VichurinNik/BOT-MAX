using SausageShop.Domain.Entities;

var customer1 = new Customer {Id = 1, Adres ="Хабаровская 74", FullName = "Иванов Иван Иваныч", Phone = "+79277604610"};
var sausage1 = new Sausage { Id = 1, Name = " Докторская", PricePerKg = 100m};
var Order1 = new Order { Id=1,WeighKg = 1.5m, Customer = customer1, Sausage = sausage1 };
customer1.Orders.Add(Order1);
Console.WriteLine(Order1.WeighKg);
Console.WriteLine(Order1.Customer.Adres);
Console.WriteLine(Order1.Sausage.PricePerKg);
Console.WriteLine(Order1.Sausage.PricePerKg);
Console.WriteLine(Order1.Sausage.PricePerKg * Order1.WeighKg);