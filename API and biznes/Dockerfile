FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY ["API and biznes.csproj", "./"]
COPY Domain/Domain.csproj Domain/
COPY Contracts/Contracts.csproj Contracts/
COPY Application/Application.csproj Application/
COPY Infrastructure/Infrastructure.csproj Infrastructure/
RUN dotnet restore "API and biznes.csproj"
COPY Domain/ Domain/
COPY Contracts/ Contracts/
COPY Application/ Application/
COPY Infrastructure/ Infrastructure/
COPY *.cs appsettings.json ./
COPY catalog/syzran.json catalog/recipes.json catalog/
RUN dotnet publish "API and biznes.csproj" -c Release --no-restore -o /out /p:UseAppHost=false
FROM mcr.microsoft.com/dotnet/aspnet:10.0-noble
RUN apt-get update && apt-get install -y --no-install-recommends libgssapi-krb5-2 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=build /out .
RUN mkdir /keys && chown "$APP_UID" /keys
USER $APP_UID
EXPOSE 8080
ENTRYPOINT ["dotnet","API and biznes.dll"]
