# Отчет по лабораторной работе №5  

**Тема:** (Program 1 CS149): Параллельная генерация фрактала Мандельброта  
**Студент:** Судаков Антон  
**Группа:** 6211-10.05.03 

## Окружение и особенности запуска на Windows

Работа выполнялась на локальной машине под Windows 11:
- **Процессор:** Intel(R) Core(TM) 5 220H (12 физических ядер, 16 логических потоков, базовая частота 2.70 ГГц).
- **Компилятор:** MSVC 19.51 (`cl.exe` из Visual Studio 2026).
- **OC:** Windows 11.

Исходный код Stanford CS149 написан под Linux (машины myth), поэтому для сборки в Windows пришлось внести правки в синтаксис:

### 1. Заголовок `CycleTimer.h`
В репозитории используется POSIX-таймер (`gettimeofday`), которого нет в MSVC. Вместо него создан кроссплатформенный `CycleTimer.h` на `std::chrono`:

```cpp
#pragma once
#include <chrono>

class CycleTimer {
public:
    static double currentSeconds() {
        using namespace std::chrono;
        return duration<double>(steady_clock::now().time_since_epoch()).count();
    }
};
```

### 2. Разбор аргументов в `main.cpp` без `getopt.h`

Заголовок `<getopt.h>` тоже POSIX-шный. В `main.cpp` убрал его подключение и переписал парсинг `-t/--threads` и `-v/--view` через `argv`:

```cpp
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <algorithm>
#include <string>

#include "CycleTimer.h"
```

А цикл `getopt_long` заменён на:

```cpp
for (int i = 1; i < argc; i++) {
    if ((strcmp(argv[i], "-t") == 0 || strcmp(argv[i], "--threads") == 0) && i + 1 < argc) {
        numThreads = atoi(argv[++i]);
    } else if ((strcmp(argv[i], "-v") == 0 || strcmp(argv[i], "--view") == 0) && i + 1 < argc) {
        int viewIndex = atoi(argv[++i]);
        if (viewIndex == 2) {
            float scaleValue = .015f;
            float shiftX = -.986f;
            float shiftY = .30f;
            scaleAndShift(x0, x1, y0, y1, scaleValue, shiftX, shiftY);
        } else if (viewIndex > 1) {
            fprintf(stderr, "Invalid view index\n");
            return 1;
        }
    } else if (strcmp(argv[i], "-?") == 0 || strcmp(argv[i], "--help") == 0) {
        usage(argv[0]);
        return 1;
    } else {
        usage(argv[0]);
        return 1;
    }
}
```

### 3. Файл `ppm.cpp`

Функция `writePPMImage()` лежит в соседней папке `common/` исходного репозитория. Файл `ppm.cpp` скопирован в папку `prog1_mandelbrot_threads`, чтобы сборка была самодостаточной.

### Команда сборки

```cmd
cl /O2 /EHsc /std:c++17 /Fe:mandelbrot.exe main.cpp mandelbrotSerial.cpp mandelbrotThread.cpp ppm.cpp
```

## Шаг 1. Блочное разбиение изображения (2–8 потоков)

В файле `mandelbrotThread.cpp` реализована функция `workerThreadStart`. Для первого варианта использовалось простое пространственное (блочное) разбиение: изображение высотой 1200 строк режется на `numThreads` непрерывных блоков. Поток `threadId` получает свой диапазон строк и вызывает `mandelbrotSerial` только для него. Последний поток забирает остаток строк, если высота не делится нацело.

```cpp
void workerThreadStart(WorkerArgs * const args) {
    int rowsPerThread = args->height / args->numThreads;
    int startRow = args->threadId * rowsPerThread;
    int numRows = rowsPerThread;

    if (args->threadId == args->numThreads - 1) {
        numRows = args->height - startRow;
    }

    mandelbrotSerial(args->x0, args->y0, args->x1, args->y1,
                     args->width, args->height,
                     startRow, numRows,
                     args->maxIterations, args->output);
}
```

Запускал программу для 2–8 потоков в двух режимах: обычный вид (**View 1**) и увеличенная область (`-v 2`, **View 2**).

### Результаты для View 1 (блочное разбиение)

| Потоков | Serial, мс | Thread, мс | Speedup |
| :--- | :--- | :--- | :--- |
| 2 | 309.126 | 139.793 | 2.21× |
| 3 | 306.665 | 170.678 | 1.80× |
| 4 | 309.175 | 114.461 | 2.70× |
| 5 | 272.928 | 112.208 | 2.43× |
| 6 | 313.185 | 87.437 | 3.58× |
| 7 | 286.944 | 82.036 | 3.50× |
| 8 | 296.299 | 73.638 | 4.02× |

### Результаты для View 2 (блочное разбиение)

| Потоков | Serial, мс | Thread, мс | Speedup |
| :--- | :--- | :--- | :--- |
| 2 | 151.011 | 93.321 | 1.62× |
| 3 | 158.699 | 73.410 | 2.16× |
| 4 | 154.507 | 64.214 | 2.41× |
| 5 | 185.289 | 55.176 | 3.36× |
| 6 | 181.088 | 49.785 | 3.64× |
| 7 | 153.615 | 45.223 | 3.40× |
| 8 | 162.225 | 43.622 | 3.72× |

## График ускорения (блочное разбиение)
<img width="1500" height="960" alt="plot_block_speedup" src="https://github.com/user-attachments/assets/11b31dff-4290-43eb-8646-72e59b00fff4" />


### Почему ускорение нелинейное?

На **View 1** хорошо виден провал на 3 потоках: ускорение падает с 2.21× до 1.80×. Это происходит из-за неравномерной вычислительной сложности разных строк фрактала: центральная часть изображения содержит больше всего точек множества Мандельброта, и для них цикл делает все 256 итераций, а на краях пиксели отсеиваются за несколько итераций.

При 3 потоках средний поток получает строки **400..799**, куда как раз попадает основная «тяжёлая» центральная область. Два других потока (верх и низ) заканчивают работу гораздо раньше и просто простаивают. Время выполнения параллельной версии определяется самым медленным потоком.

## Шаг 2. Замеры времени работы каждого потока

Чтобы убедиться в причине провала, внутри `workerThreadStart` добавили замеры времени с помощью `CycleTimer::currentSeconds()` в начале и в конце работы потока:

```cpp
void workerThreadStart(WorkerArgs * const args) {
    double startTime = CycleTimer::currentSeconds();

    int rowsPerThread = args->height / args->numThreads;
    int startRow = args->threadId * rowsPerThread;
    int numRows = rowsPerThread;
    if (args->threadId == args->numThreads - 1) {
        numRows = args->height - startRow;
    }

    mandelbrotSerial(args->x0, args->y0, args->x1, args->y1,
                     args->width, args->height,
                     startRow, numRows,
                     args->maxIterations, args->output);

    double endTime = CycleTimer::currentSeconds();
    printf("[thread %d] rows %d..%d: %.3f ms\n",
           args->threadId, startRow, startRow + numRows - 1,
           (endTime - startTime) * 1000.0);
}
```

Запуск с 3 потоками на **View 1** (`mandelbrot.exe -t 3`). Программа делает 5 прогонов и печатает время каждого потока:

| Поток | Строки | Время по 5 прогонам, мс | Среднее, мс |
| :--- | :--- | :--- | :--- |
| 0 | 0..399 (верх) | 66.6; 55.2; 73.8; 58.8; 54.4 | 61.7 |
| 1 | 400..799 (центр) | 176.5; 246.6; 184.7; 174.6; 166.6 | 189.8 |
| 2 | 800..1199 (низ) | 66.0; 55.9; 73.9; 57.8; 54.2 | 61.6 |

Общее время программы в этом запуске: 168.8 мс (speedup 1.58×).

## Дисбаланс потоков
<img width="1300" height="920" alt="plot_thread_imbalance" src="https://github.com/user-attachments/assets/d40e9ae4-67b0-47c7-b203-b70f8746124c" />

Замеры наглядно объясняют провал: поток 1 работает в ~3 раза дольше потоков 0 и 2. Поскольку потоки завершают только после того, как отработает самый медленный из них, эффективное ускорение съедается простоем двух быстрых потоков.

---

## Шаг 3. Улучшенное разбиение: чередование строк (row-interleaved)

Чтобы равномерно распределить «тяжёлые» и «лёгкие» строки между всеми потоками без синхронизации и без подгонки под конкретное число потоков, применяется статическое чередование строк. Поток с номером `threadId` обрабатывает строки `threadId, threadId + numThreads, threadId + 2*numThreads, ...`. Одна и та же формула работает для любого `N`.

```cpp
void workerThreadStart(WorkerArgs * const args) {
    double startTime = CycleTimer::currentSeconds();

    for (int row = args->threadId; row < (int)args->height; row += args->numThreads) {
        mandelbrotSerial(args->x0, args->y0, args->x1, args->y1,
                         args->width, args->height,
                         row, 1,
                         args->maxIterations, args->output);
    }

    double endTime = CycleTimer::currentSeconds();
    printf("[thread %d]: %.3f ms\n", args->threadId,
           (endTime - startTime) * 1000.0);
}
```

Проверка корректности (`verifyResult`) проходит без ошибок - результаты потоков полностью совпадают с последовательной версией.

### Результаты для 8 потоков

| Режим | Serial, мс | Thread, мс | Speedup |
| :--- | :--- | :--- | :--- |
| View 1, 8 потоков | 267.623 | 50.750 | 5.27× |
| View 2, 8 потоков | 147.399 | 30.585 | 4.82× |

После перехода на чередование строк время потоков на 8 потоках (View 1) выровнялось: все потоки отработали за 34–47 мс (разброс около 1.3× против 3× при блочном разбиении).

Почему получилось ~5×, а не 7–8×, как в оригинальном задании для myth-машин?

1. На myth-машинах стоят однородные 4-ядерные процессоры Intel Core i7 с Hyper-Threading (8 логических потоков). У меня гибридный Intel Core 5 220H: 4 быстрых P-ядра и 8 медленных E-ядер.
2. Потоки, попавшие на E-ядра, работают заметно медленнее потоков на P-ядрах, поэтому самые медленные потоки снова ограничивают общее время.
3. При загрузке всех ядер снижается частота Turbo Boost (с 4+ ГГц до ~2.7–3 ГГц), что дополнительно уменьшает ускорение относительно однопоточного запуска на максимальной частоте.

---

## Шаг 4. Запуск с 16 потоками

| Режим | Serial, мс | Thread, мс | Speedup |
| :--- | :--- | :--- | :--- |
| View 1, 8 потоков | 267.623 | 50.750 | 5.27× |
| View 1, 16 потоков | 267.950 | 41.862 | **6.40×** |
| View 2, 8 потоков | 147.399 | 30.585 | 4.82× |
| View 2, 16 потоков | 155.302 | 23.581 | **6.59×** |

## График ускорения (чередование)
<img width="1300" height="920" alt="plot_interleaved_speedup" src="https://github.com/user-attachments/assets/eadba364-c69a-4dc7-ab27-691cf9c03c64" />


В оригинальном задании (на 4-ядерном CPU с 8 потоками) запуск с 16 потоками не даёт прироста, так как аппаратно доступно только 8 потоков. В моём случае процессор имеет 16 логических потоков, поэтому переход с 8 на 16 потоков даёт заметный прирост.

## Выводы

1. Простое блочное разбиение изображения по строкам корректно работает, но даёт плохое ускорение (**1.80×** на **3** потоках, **4.02×** на **8**) из-за неравномерной стоимости пикселей: центральные строки фрактала намного тяжелее крайних. Замеры времени по потокам это подтверждают: при **3** потоках центральный поток работает **~170–247** мс против **~54–74** мс у крайних.
2. Замена разбиения на чередование строк (**row-interleaved**) выравнивает нагрузку между потоками без синхронизации и без привязки к конкретному числу потоков. Ускорение на **8** потоках растёт до **5.27×** (View 1) и **4.82×** (View 2).
3. На **16** потоках ускорение продолжает расти - до **6.40×** (View 1) и **6.59×** (View 2), так как процессор имеет **16** логических потоков. Ограничивающими факторами являются наличие в моем процессоре 4 быстрых и 8 медленных ядер и снижение частоты при многопоточной нагрузке.
